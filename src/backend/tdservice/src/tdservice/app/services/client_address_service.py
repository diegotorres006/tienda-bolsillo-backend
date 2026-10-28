from datetime import datetime

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.models import ClienteDireccion
from tdservice.app.models.enums import EstadoSolicitudEnum
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.repository.client_address_repository import (
    clear_other_primary_addresses,
    create_client_address,
    delete_client_address,
    get_client_address_by_id,
    get_client_addresses,
    get_total_client_addresses,
    update_client_address,
)
from tdservice.app.schemas.request.cliente_direccion import (
    ClienteDireccionCreateRequest,
    ClienteDireccionUpdateRequest,
)
from tdservice.app.schemas.response.cliente_direccion import (
    ClienteDireccionesListResponse,
    ClienteDireccionSchema,
)
from tdservice.app.services.geo_reverse_service import get_geo_reverse_service
from tdservice.app.services.interfaces.client_address_service import (
    IClientAddressService,
)

# Estados de solicitud que bloquean editar/eliminar la dirección vinculada
_ESTADOS_BLOQUEANTES = {EstadoSolicitudEnum.ACTIVO, EstadoSolicitudEnum.ACEPTADA}


def _limpiar(valor: str | None) -> str | None:
    """Los campos de calle son opcionales: "" y "   " son lo mismo que no
    haberlos llenado, y deben quedar en NULL, no como texto vacío."""
    if valor is None:
        return None
    limpio = valor.strip()
    return limpio or None


class ClientAddressService(IClientAddressService):
    def _agendar_territorio(
        self, background_tasks: BackgroundTasks | None, direccion_id: int
    ) -> None:
        """Provincia/cantón/parroquia se derivan de la coordenada después de
        responder: son un enriquecimiento, no un requisito para guardar."""
        if background_tasks is None:
            return
        background_tasks.add_task(
            get_geo_reverse_service().completar_direccion_cliente, direccion_id
        )

    def _is_locked(self, db: Session, address_id: int) -> bool:
        """Retorna True si la dirección está vinculada a una solicitud activa."""
        return (
            db.query(Solicitud)
            .filter(
                Solicitud.cliente_direccion_id == address_id,
                Solicitud.estado.in_(_ESTADOS_BLOQUEANTES),
            )
            .first()
        ) is not None

    def _to_schema(self, address: ClienteDireccion, db: Session) -> ClienteDireccionSchema:
        return ClienteDireccionSchema(
            id=address.id,
            cliente_id=address.cliente_id,
            latitud=address.latitud,
            longitud=address.longitud,
            tiene_ubicacion=address.tiene_ubicacion,
            provincia_id=address.provincia_id,
            provincia_nombre=address.provincia.nombre if address.provincia else "",
            canton_id=address.canton_id,
            canton_nombre=address.canton.nombre if address.canton else "",
            parroquia_id=address.parroquia_id,
            parroquia_nombre=address.parroquia.nombre if address.parroquia else "",
            calle_principal=address.calle_principal,
            calle_secundaria=address.calle_secundaria,
            numero_casa=address.numero_casa,
            referencia=address.referencia,
            es_principal=address.es_principal,
            is_locked=self._is_locked(db, address.id),
            created_at=address.created_at,
            updated_at=address.updated_at,
        )

    def _check_not_locked(self, db: Session, address: ClienteDireccion) -> None:
        if self._is_locked(db, address.id):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="No puedes modificar esta dirección porque está vinculada a una solicitud activa.",
            )

    def _unlink_non_blocking_requests(self, db: Session, address_id: int) -> None:
        """Desvincula solicitudes historicas para permitir eliminar la direccion."""
        (
            db.query(Solicitud)
            .filter(
                Solicitud.cliente_direccion_id == address_id,
                ~Solicitud.estado.in_(_ESTADOS_BLOQUEANTES),
            )
            .update({Solicitud.cliente_direccion_id: None}, synchronize_session=False)
        )

    def create(
        self,
        db: Session,
        cliente_id: int,
        payload: ClienteDireccionCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> ClienteDireccionSchema:
        try:
            if payload.es_principal:
                clear_other_primary_addresses(db, cliente_id=cliente_id)

            address = ClienteDireccion(
                cliente_id=cliente_id,
                latitud=payload.latitud,
                longitud=payload.longitud,
                calle_principal=_limpiar(payload.calle_principal),
                calle_secundaria=_limpiar(payload.calle_secundaria),
                numero_casa=_limpiar(payload.numero_casa),
                referencia=payload.referencia,
                es_principal=payload.es_principal,
            )
            created = create_client_address(db, address)
            self._agendar_territorio(background_tasks, created.id)
            return self._to_schema(created, db)
        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"No se pudo crear la direccion: {e!s}",
            )

    def list_by_client(self, db: Session, cliente_id: int) -> ClienteDireccionesListResponse:
        items = get_client_addresses(db, cliente_id=cliente_id)
        return ClienteDireccionesListResponse(
            items=[self._to_schema(i, db) for i in items],
            total=get_total_client_addresses(db, cliente_id=cliente_id),
        )

    def get_one(self, db: Session, cliente_id: int, address_id: int) -> ClienteDireccionSchema:
        address = get_client_address_by_id(db, cliente_id=cliente_id, address_id=address_id)
        if not address:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Direccion no encontrada",
            )
        return self._to_schema(address, db)

    def update(
        self,
        db: Session,
        cliente_id: int,
        address_id: int,
        payload: ClienteDireccionUpdateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> ClienteDireccionSchema:
        address = get_client_address_by_id(db, cliente_id=cliente_id, address_id=address_id)
        if not address:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Direccion no encontrada",
            )

        self._check_not_locked(db, address)

        try:
            if payload.es_principal is True:
                clear_other_primary_addresses(
                    db,
                    cliente_id=cliente_id,
                    exclude_id=address.id,
                )

            movio_el_punto = payload.latitud is not None
            if movio_el_punto:
                address.latitud = payload.latitud
                address.longitud = payload.longitud
                # El territorio derivado pertenece a la coordenada anterior:
                # se limpia y se vuelve a resolver en segundo plano.
                address.provincia_id = None
                address.canton_id = None
                address.parroquia_id = None
            if payload.calle_principal is not None:
                address.calle_principal = _limpiar(payload.calle_principal)
            if payload.calle_secundaria is not None:
                address.calle_secundaria = _limpiar(payload.calle_secundaria)
            if payload.numero_casa is not None:
                address.numero_casa = _limpiar(payload.numero_casa)
            if payload.referencia is not None:
                address.referencia = payload.referencia
            if payload.es_principal is not None:
                address.es_principal = payload.es_principal

            address.updated_at = datetime.now()
            updated = update_client_address(db, address)
            if movio_el_punto:
                self._agendar_territorio(background_tasks, updated.id)
            return self._to_schema(updated, db)
        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"No se pudo actualizar la direccion: {e!s}",
            )

    def delete(self, db: Session, cliente_id: int, address_id: int) -> None:
        address = get_client_address_by_id(db, cliente_id=cliente_id, address_id=address_id)
        if not address:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Direccion no encontrada",
            )
        self._check_not_locked(db, address)
        try:
            self._unlink_non_blocking_requests(db, address.id)
            delete_client_address(db, address)
        except IntegrityError:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="No puedes eliminar esta dirección porque está vinculada a una solicitud activa.",
            )
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"No se pudo eliminar la direccion: {e!s}",
            )


def get_client_address_service() -> IClientAddressService:
    return ClientAddressService()
