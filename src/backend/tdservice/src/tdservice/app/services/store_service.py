import secrets
import string
from datetime import datetime
from math import ceil

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.enums import (
    ESTADOS_OFERTA_VIVOS,
    EstadoDireccionEnum,
    EstadoLocalEnum,
    TipoLocalEnum,
)
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.repository.store_repository import (
    create_store,
    delete_store,
    get_store_by_id,
    get_stores_by_matriz_id,
    get_stores_with_filters,
    update_store,
)
from tdservice.app.schemas.request.store import StoreCreateRequest, StoreUpdateRequest
from tdservice.app.schemas.response.store import PaginatedStoresResponse, StoreSchema
from tdservice.app.services.interfaces.store_service import IStoreService


class StoreService(IStoreService):
    """
    Servicio encargado de manejar las operaciones relacionadas con stores.
    """

    def _get_direccion_id(self, db: Session, store_id: int) -> int | None:
        """
        Obtiene el ID de la dirección principal del store, o la primera activa si no hay principal.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            store_id (int): ID del store

        Returns:
            int | None: ID de la dirección principal o primera activa, None si no hay direcciones
        """
        direccion_principal = (
            db.query(Direccion)
            .filter(
                Direccion.local_proveedor_id == store_id,
                Direccion.es_principal == True,
                Direccion.estado == EstadoDireccionEnum.ACTIVO,
            )
            .first()
        )

        if direccion_principal:
            return direccion_principal.id

        direccion_activa = (
            db.query(Direccion)
            .filter(
                Direccion.local_proveedor_id == store_id,
                Direccion.estado == EstadoDireccionEnum.ACTIVO,
            )
            .first()
        )

        if direccion_activa:
            return direccion_activa.id

        return None

    def _store_to_schema(self, db: Session, store: LocalProveedor) -> StoreSchema:
        """
        Convierte un LocalProveedor a StoreSchema incluyendo el direccion_id.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            store (LocalProveedor): Store a convertir

        Returns:
            StoreSchema: Schema con direccion_id incluido
        """
        direccion_id = self._get_direccion_id(db, store.id)
        store_dict = {
            "id": store.id,
            "proveedor_id": store.proveedor_id,
            "matriz_id": store.matriz_id,
            "tipo_local": store.tipo_local,
            "codigo_local": store.codigo_local,
            "nombre_local": store.nombre_local,
            "activo_recibir_solicitudes": store.activo_recibir_solicitudes,
            "estado": store.estado,
            "direccion_id": direccion_id,
            "created_at": store.created_at,
            "updated_at": store.updated_at,
        }
        return StoreSchema(**store_dict)

    def _generate_store_code(self, db: Session, tipo_local: TipoLocalEnum) -> str:
        """
        Genera un código único para un store de proveedor (máximo 20 caracteres).

        Args:
            db (Session): Sesión activa de SQLAlchemy
            tipo_local (TipoLocalEnum): Tipo de local (MATRIZ o SUCURSAL)

        Returns:
            str: Código único generado

        Raises:
            HTTPException: Si no se puede generar un código único después de varios intentos
        """
        prefix = f"LOC-{tipo_local.value}-"
        max_suffix_length = 20 - len(prefix)

        alphabet = string.ascii_uppercase + string.digits
        max_attempts = 100

        for _ in range(max_attempts):
            suffix = "".join(secrets.choice(alphabet) for _ in range(max_suffix_length))
            code = f"{prefix}{suffix}"

            if not db.query(LocalProveedor).filter(
                LocalProveedor.codigo_local == code
            ).first():
                return code

        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"No se pudo generar un código de store único después de {max_attempts} intentos",
        )

    def _validate_matriz_sucursal(
        self,
        db: Session,
        proveedor_id: int,
        tipo_local: TipoLocalEnum,
        matriz_id: int | None = None,
    ) -> None:
        """
        Valida la relación matriz/sucursal.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            proveedor_id (int): ID del proveedor
            tipo_local (TipoLocalEnum): Tipo de local
            matriz_id (int | None): ID de la matriz si es sucursal

        Raises:
            HTTPException: Si la validación falla
        """
        if tipo_local == TipoLocalEnum.SUCURSAL and not matriz_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="SUCURSAL requiere matriz_id",
            )

        if matriz_id:
            matriz = get_store_by_id(db, matriz_id)
            if not matriz:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Matriz no encontrada",
                )
            if matriz.proveedor_id != proveedor_id:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La matriz no pertenece al mismo proveedor",
                )
            if matriz.tipo_local != TipoLocalEnum.MATRIZ:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La matriz debe ser de tipo MATRIZ",
                )

    def create_store(
        self,
        db: Session, proveedor_id: int, store_data: StoreCreateRequest
    ) -> StoreSchema:
        """
        Crea un nuevo store en la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            proveedor_id (int): ID del proveedor (se infiere del usuario autenticado)
            store_data (StoreCreateRequest): Datos del store a crear

        Returns:
            StoreSchema: Store creado

        Raises:
            HTTPException: Si hay errores de validación o inesperados
        """
        try:
            self._validate_matriz_sucursal(
                db, proveedor_id, store_data.tipo_local, store_data.matriz_id
            )

            codigo_local = self._generate_store_code(db, store_data.tipo_local)

            store = LocalProveedor(
                proveedor_id=proveedor_id,
                matriz_id=store_data.matriz_id,
                tipo_local=store_data.tipo_local,
                codigo_local=codigo_local,
                nombre_local=store_data.nombre_local,
                activo_recibir_solicitudes=store_data.activo_recibir_solicitudes,
                estado=EstadoLocalEnum.ACTIVO,
            )

            created_store = create_store(db, store)
            return self._store_to_schema(db, created_store)

        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al crear el store: {e!s}",
            )

    def get_store_by_id(self, db: Session, store_id: int) -> StoreSchema:
        """
        Obtiene un store por su ID.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            store_id (int): ID del store

        Returns:
            StoreSchema: Store encontrado

        Raises:
            HTTPException: Si el store no existe
        """
        store = get_store_by_id(db, store_id)
        if not store:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Store no encontrado",
            )

        return self._store_to_schema(db, store)

    def update_store(
        self,
        db: Session, store_id: int, store_data: StoreUpdateRequest
    ) -> StoreSchema:
        """
        Actualiza un store existente.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            store_id (int): ID del store a actualizar
            store_data (StoreUpdateRequest): Datos a actualizar

        Returns:
            StoreSchema: Store actualizado

        Raises:
            HTTPException: Si el store no existe o hay errores
        """
        store = get_store_by_id(db, store_id)
        if not store:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Store no encontrado",
            )

        try:
            tipo_local = store_data.tipo_local or store.tipo_local
            matriz_id = store_data.matriz_id if store_data.matriz_id is not None else store.matriz_id

            if store_data.tipo_local is not None or store_data.matriz_id is not None:
                self._validate_matriz_sucursal(
                    db, store.proveedor_id, tipo_local, matriz_id
                )

            if (
                store.tipo_local == TipoLocalEnum.MATRIZ
                and store_data.tipo_local == TipoLocalEnum.SUCURSAL
            ):
                sucursales = get_stores_by_matriz_id(db, store.id)
                if sucursales:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail="No se puede convertir una MATRIZ en SUCURSAL si tiene sucursales asociadas",
                    )

            if store_data.matriz_id is not None:
                store.matriz_id = store_data.matriz_id
            if store_data.tipo_local is not None:
                store.tipo_local = store_data.tipo_local
            if store_data.nombre_local is not None:
                store.nombre_local = store_data.nombre_local
            if store_data.activo_recibir_solicitudes is not None:
                store.activo_recibir_solicitudes = store_data.activo_recibir_solicitudes
            if store_data.estado is not None:
                store.estado = store_data.estado

            store.updated_at = datetime.now()
            updated_store = update_store(db, store)
            return self._store_to_schema(db, updated_store)

        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al actualizar el store: {e!s}",
            )

    def delete_store(self, db: Session, store_id: int) -> None:
        """
        Elimina un store de la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            store_id (int): ID del store a eliminar

        Raises:
            HTTPException: Si el store no existe, tiene sucursales u ofertas activas
        """
        store = get_store_by_id(db, store_id)
        if not store:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Store no encontrado",
            )

        try:
            if store.tipo_local == TipoLocalEnum.MATRIZ:
                sucursales = get_stores_by_matriz_id(db, store_id)
                if sucursales:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail="No se puede eliminar una MATRIZ que tiene sucursales asociadas",
                    )

            ofertas = (
                db.query(Oferta)
                .filter(
                    Oferta.local_id == store_id,
                    Oferta.estado.in_(ESTADOS_OFERTA_VIVOS),
                )
                .count()
            )
            if ofertas > 0:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="No se puede eliminar un store que tiene ofertas activas",
                )

            deleted = delete_store(db, store_id)
            if not deleted:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="No se pudo eliminar el store",
                )

        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al eliminar el store: {e!s}",
            )

    def get_stores_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        proveedor_id: int | None = None,
        matriz_id: int | None = None,
        tipo_local: str | None = None,
        estado: str | None = None,
        activo_recibir_solicitudes: bool | None = None,
    ) -> PaginatedStoresResponse:
        """
        Obtiene stores paginados con filtros.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            page (int): Número de página
            limit (int): Límite de resultados por página
            proveedor_id (int | None): Filtro por ID de proveedor
            matriz_id (int | None): Filtro por ID de matriz
            tipo_local (str | None): Filtro por tipo de local
            estado (str | None): Filtro por estado
            activo_recibir_solicitudes (bool | None): Filtro por activo_recibir_solicitudes

        Returns:
            PaginatedStoresResponse: Stores paginados

        Raises:
            HTTPException: Si hay errores de validación o inesperados
        """
        try:
            tipo_local_enum = None
            if tipo_local:
                try:
                    tipo_local_enum = TipoLocalEnum(tipo_local)
                except ValueError:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail=f"Tipo de local inválido: {tipo_local}",
                    )

            estado_enum = None
            if estado:
                try:
                    estado_enum = EstadoLocalEnum(estado)
                except ValueError:
                    raise HTTPException(
                        status_code=status.HTTP_400_BAD_REQUEST,
                        detail=f"Estado inválido: {estado}",
                    )

            stores, total_count = get_stores_with_filters(
                db=db,
                page=page,
                limit=limit,
                proveedor_id=proveedor_id,
                matriz_id=matriz_id,
                tipo_local=tipo_local_enum,
                estado=estado_enum,
                activo_recibir_solicitudes=activo_recibir_solicitudes,
            )

            total_pages = ceil(total_count / limit) if total_count > 0 else 0

            store_schemas = [
                self._store_to_schema(db, store) for store in stores
            ]

            return PaginatedStoresResponse(
                items=store_schemas,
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
                detail=f"Error inesperado al obtener los stores: {e!s}",
            )



def get_store_service() -> IStoreService:
    return StoreService()
