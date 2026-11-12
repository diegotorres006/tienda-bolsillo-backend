from datetime import datetime
from math import ceil

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models.Direccion import Canton, Direccion, Parroquia
from tdservice.app.models.enums import EstadoDireccionEnum, TipoDireccionEnum
from tdservice.app.repository.address_repository import (
    create_address,
    delete_address,
    get_address_by_id,
    get_addresses_with_filters,
    update_address,
)
from tdservice.app.schemas.request.direccion import (
    DireccionCreateSchema,
    DireccionUpdateRequest,
)
from tdservice.app.schemas.response.direccion import (
    DireccionSchema,
    PaginatedDireccionesResponse,
)
from tdservice.app.core.exceptions import LocationCoverageError
from tdservice.app.services.interfaces.address_service import IAddressService
from tdservice.app.utils.location_validation import (
    validate_cuenca_coverage,
    validate_ecuador_geography,
)


class AddressService(IAddressService):
    """
    Servicio encargado de manejar las operaciones relacionadas con direcciones.
    """

    def _validate_geographic_hierarchy(
        self,
        db: Session,
        provincia_id: int | None = None,
        canton_id: int | None = None,
        parroquia_id: int | None = None,
    ) -> None:
        """
        Valida la jerarquía geográfica: provincia -> canton -> parroquia.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            provincia_id (int | None): ID de provincia
            canton_id (int | None): ID de cantón
            parroquia_id (int | None): ID de parroquia

        Raises:
            HTTPException: Si la jerarquía geográfica no es válida
        """
        if canton_id and not provincia_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Se requiere provincia_id si especifica canton_id",
            )

        if parroquia_id and not canton_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Se requiere canton_id si especifica parroquia_id",
            )

        if canton_id and provincia_id:
            canton = db.query(Canton).filter(Canton.id == canton_id).first()
            if not canton:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Cantón no encontrado",
                )
            if canton.provincia_id != provincia_id:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="El cantón no pertenece a la provincia especificada",
                )

        if parroquia_id and canton_id:
            parroquia = db.query(Parroquia).filter(Parroquia.id == parroquia_id).first()
            if not parroquia:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Parroquia no encontrada",
                )
            if parroquia.canton_id != canton_id:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La parroquia no pertenece al cantón especificado",
                )

    def _handle_principal_address(
        self,
        db: Session,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
        local_proveedor_id: int | None = None,
        exclude_address_id: int | None = None,
    ) -> None:
        """
        Desactiva otras direcciones principales cuando se marca una como principal.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            cliente_id (int | None): ID de cliente
            proveedor_id (int | None): ID de proveedor
            local_proveedor_id (int | None): ID de local
            exclude_address_id (int | None): ID de dirección a excluir de la búsqueda
        """
        query = db.query(Direccion).filter(
            Direccion.es_principal == True,
            Direccion.estado == EstadoDireccionEnum.ACTIVO,
        )

        if cliente_id:
            query = query.filter(Direccion.cliente_id == cliente_id)
        elif proveedor_id:
            query = query.filter(Direccion.proveedor_id == proveedor_id)
        elif local_proveedor_id:
            query = query.filter(Direccion.local_proveedor_id == local_proveedor_id)

        if exclude_address_id:
            query = query.filter(Direccion.id != exclude_address_id)

        existing_principal = query.all()

        for addr in existing_principal:
            addr.es_principal = False

    def create_address(
        self,
        db: Session, address_data: DireccionCreateSchema
    ) -> DireccionSchema:
        """
        Crea una nueva dirección en la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            address_data (DireccionCreateSchema): Datos de la dirección a crear

        Returns:
            DireccionSchema: Dirección creada

        Raises:
            HTTPException: Si hay errores de validación o inesperados
        """
        try:
            self._validate_geographic_hierarchy(
                db,
                address_data.provincia_id,
                address_data.canton_id,
                address_data.parroquia_id,
            )
            validate_ecuador_geography(
                float(address_data.latitud),
                float(address_data.longitud),
                address_data.provincia_id,
            )
            validate_cuenca_coverage(
                db, float(address_data.latitud), float(address_data.longitud)
            )

            if address_data.es_principal:
                self._handle_principal_address(
                    db,
                    address_data.cliente_id,
                    address_data.proveedor_id,
                    address_data.local_proveedor_id,
                )

            address = Direccion(
                cliente_id=address_data.cliente_id,
                proveedor_id=address_data.proveedor_id,
                local_proveedor_id=address_data.local_proveedor_id,
                partner_id=address_data.partner_id,
                tipo_direccion=address_data.tipo_direccion,
                provincia_id=address_data.provincia_id,
                canton_id=address_data.canton_id,
                parroquia_id=address_data.parroquia_id,
                zona=address_data.zona,
                barrio=address_data.barrio,
                sector=address_data.sector,
                lotizacion=address_data.lotizacion,
                edificio=address_data.edificio,
                avenida_principal=address_data.avenida_principal,
                avenida_secundaria=address_data.avenida_secundaria,
                numero_casa=address_data.numero_casa,
                referencia=address_data.referencia,
                detalles=address_data.detalles,
                latitud=address_data.latitud,
                longitud=address_data.longitud,
                coordenada_google_maps=address_data.coordenada_google_maps,
                es_principal=address_data.es_principal,
                estado=EstadoDireccionEnum.ACTIVO,
            )

            created_address = create_address(db, address)
            return DireccionSchema.model_validate(created_address)

        except LocationCoverageError:
            raise
        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al crear la dirección: {e!s}",
            )

    def get_address_by_id(self, db: Session, address_id: int) -> DireccionSchema:
        """
        Obtiene una dirección por su ID.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            address_id (int): ID de la dirección

        Returns:
            DireccionSchema: Dirección encontrada

        Raises:
            HTTPException: Si la dirección no existe
        """
        address = get_address_by_id(db, address_id)
        if not address:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Dirección no encontrada",
            )

        return DireccionSchema.model_validate(address)

    def update_address(
        self,
        db: Session,
        address_id: int,
        address_data: DireccionUpdateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> DireccionSchema:
        """
        Actualiza una dirección existente.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            address_id (int): ID de la dirección a actualizar
            address_data (DireccionUpdateRequest): Datos a actualizar

        Returns:
            DireccionSchema: Dirección actualizada

        Raises:
            HTTPException: Si la dirección no existe o hay errores
        """
        address = get_address_by_id(db, address_id)
        if not address:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Dirección no encontrada",
            )

        try:
            provincia_id = address_data.provincia_id or address.provincia_id
            canton_id = address_data.canton_id or address.canton_id
            parroquia_id = address_data.parroquia_id or address.parroquia_id

            if (
                address_data.provincia_id is not None
                or address_data.canton_id is not None
                or address_data.parroquia_id is not None
            ):
                self._validate_geographic_hierarchy(
                    db, provincia_id, canton_id, parroquia_id
                )

            if address_data.es_principal is True:
                self._handle_principal_address(
                    db,
                    address_data.cliente_id or address.cliente_id,
                    address_data.proveedor_id or address.proveedor_id,
                    address_data.local_proveedor_id or address.local_proveedor_id,
                    exclude_address_id=address_id,
                )

            if address_data.cliente_id is not None:
                address.cliente_id = address_data.cliente_id
            if address_data.proveedor_id is not None:
                address.proveedor_id = address_data.proveedor_id
            if address_data.local_proveedor_id is not None:
                address.local_proveedor_id = address_data.local_proveedor_id
            if address_data.partner_id is not None:
                address.partner_id = address_data.partner_id
            if address_data.tipo_direccion is not None:
                address.tipo_direccion = address_data.tipo_direccion
            if address_data.provincia_id is not None:
                address.provincia_id = address_data.provincia_id
            if address_data.canton_id is not None:
                address.canton_id = address_data.canton_id
            if address_data.parroquia_id is not None:
                address.parroquia_id = address_data.parroquia_id
            if address_data.zona is not None:
                address.zona = address_data.zona
            if address_data.barrio is not None:
                address.barrio = address_data.barrio
            if address_data.sector is not None:
                address.sector = address_data.sector
            if address_data.lotizacion is not None:
                address.lotizacion = address_data.lotizacion
            if address_data.edificio is not None:
                address.edificio = address_data.edificio
            if address_data.avenida_principal is not None:
                address.avenida_principal = address_data.avenida_principal
            if address_data.avenida_secundaria is not None:
                address.avenida_secundaria = address_data.avenida_secundaria
            if address_data.numero_casa is not None:
                address.numero_casa = address_data.numero_casa
            if address_data.referencia is not None:
                address.referencia = address_data.referencia
            if address_data.detalles is not None:
                address.detalles = address_data.detalles
            new_lat = address_data.latitud if address_data.latitud is not None else address.latitud
            new_lon = address_data.longitud if address_data.longitud is not None else address.longitud
            if new_lat is not None and new_lon is not None and (
                address_data.latitud is not None
                or address_data.longitud is not None
                or address_data.provincia_id is not None
            ):
                validate_ecuador_geography(float(new_lat), float(new_lon), provincia_id)
                validate_cuenca_coverage(db, float(new_lat), float(new_lon))
            if address_data.latitud is not None:
                address.latitud = address_data.latitud
            if address_data.longitud is not None:
                address.longitud = address_data.longitud
            if address_data.coordenada_google_maps is not None:
                address.coordenada_google_maps = address_data.coordenada_google_maps
            if address_data.es_principal is not None:
                address.es_principal = address_data.es_principal
            if address_data.estado is not None:
                address.estado = address_data.estado

            address.updated_at = datetime.now()
            updated_address = update_address(db, address)

            # Si cambiaron las coordenadas de un local, recalcular distancias de sus ofertas
            coords_changed = (
                address_data.latitud is not None or address_data.longitud is not None
            )
            if coords_changed and address.local_proveedor_id:
                from tdservice.app.services.offer_service import OfferService
                offer_service = OfferService()
                if background_tasks is not None:
                    # Puede implicar varias llamadas HTTP a Google Maps (una por
                    # oferta activa del local); no bloquear la respuesta de la
                    # actualización de dirección esperando a que terminen.
                    background_tasks.add_task(
                        offer_service.recalculate_distances_for_local_task,
                        address.local_proveedor_id,
                    )
                else:
                    offer_service.recalculate_distances_for_local(db, address.local_proveedor_id)

            return DireccionSchema.model_validate(updated_address)

        except LocationCoverageError:
            raise
        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al actualizar la dirección: {e!s}",
            )

    def delete_address(self, db: Session, address_id: int) -> None:
        """
        Elimina una dirección de la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            address_id (int): ID de la dirección a eliminar

        Raises:
            HTTPException: Si la dirección no existe o hay errores
        """
        address = get_address_by_id(db, address_id)
        if not address:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Dirección no encontrada",
            )

        try:
            deleted = delete_address(db, address_id)
            if not deleted:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="No se pudo eliminar la dirección",
                )

        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al eliminar la dirección: {e!s}",
            )

    def get_addresses_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
        local_proveedor_id: int | None = None,
        tipo_direccion: str | None = None,
        estado: str | None = None,
        es_principal: bool | None = None,
    ) -> PaginatedDireccionesResponse:
        """
        Obtiene direcciones paginadas con filtros.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            page (int): Número de página
            limit (int): Límite de resultados por página
            cliente_id (int | None): Filtro por ID de cliente
            proveedor_id (int | None): Filtro por ID de proveedor
            local_proveedor_id (int | None): Filtro por ID de local
            tipo_direccion (str | None): Filtro por tipo de dirección
            estado (str | None): Filtro por estado
            es_principal (bool | None): Filtro por dirección principal

        Returns:
            PaginatedDireccionesResponse: Direcciones paginadas
        """
        try:
            tipo_direccion_enum = None
            if tipo_direccion:
                try:
                    tipo_direccion_enum = TipoDireccionEnum(tipo_direccion)
                except ValueError:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail=f"Tipo de dirección inválido: {tipo_direccion}",
                    )

            estado_enum = None
            if estado:
                try:
                    estado_enum = EstadoDireccionEnum(estado)
                except ValueError:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail=f"Estado inválido: {estado}",
                    )

            addresses, total_count = get_addresses_with_filters(
                db=db,
                page=page,
                limit=limit,
                cliente_id=cliente_id,
                proveedor_id=proveedor_id,
                local_proveedor_id=local_proveedor_id,
                tipo_direccion=tipo_direccion_enum,
                estado=estado_enum,
                es_principal=es_principal,
            )

            total_pages = ceil(total_count / limit) if total_count > 0 else 0

            address_schemas = [
                DireccionSchema.model_validate(address) for address in addresses
            ]

            return PaginatedDireccionesResponse(
                items=address_schemas,
                page=page,
                limit=limit,
                total=total_count,
                total_pages=total_pages,
            )

        except HTTPException:
            raise
        except Exception as e:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al obtener las direcciones: {e!s}",
            )



def get_address_service() -> IAddressService:
    return AddressService()
