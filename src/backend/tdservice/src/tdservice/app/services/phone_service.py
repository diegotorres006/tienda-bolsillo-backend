from datetime import datetime
from math import ceil

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoTelefonoEnum
from tdservice.app.models.Telefono import Telefono
from tdservice.app.repository.phone_repository import (
    create_phone,
    delete_phone,
    get_phone_by_id,
    get_phones_with_filters,
    update_phone,
)
from tdservice.app.schemas.request.telefono import (
    TelefonoCreateSchema,
    TelefonoUpdateRequest,
)
from tdservice.app.schemas.response.telefono import (
    PaginatedTelefonosResponse,
    TelefonoSchema,
)
from tdservice.app.services.interfaces.phone_service import IPhoneService


class PhoneService(IPhoneService):
    """
    Servicio encargado de manejar las operaciones relacionadas con teléfonos.
    """

    def create_phone(self, db: Session, phone_data: TelefonoCreateSchema) -> TelefonoSchema:
        """
        Crea un nuevo teléfono en la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            phone_data (TelefonoCreateSchema): Datos del teléfono a crear

        Returns:
            TelefonoSchema: Teléfono creado

        Raises:
            HTTPException: Si hay errores de integridad o inesperados
        """
        try:
            phone = Telefono(
                cliente_id=phone_data.cliente_id,
                proveedor_id=phone_data.proveedor_id,
                local_proveedor_id=phone_data.local_proveedor_id,
                partner_id=phone_data.partner_id,
                tipo_telefono=phone_data.tipo_telefono,
                numero=phone_data.numero,
                extension=phone_data.extension,
                verificado=phone_data.verificado,
                estado=EstadoTelefonoEnum.ACTIVO,
            )

            created_phone = create_phone(db, phone)
            return TelefonoSchema.model_validate(created_phone)

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al crear el teléfono: {e!s}",
            )

    def get_phone_by_id(self, db: Session, phone_id: int) -> TelefonoSchema:
        """
        Obtiene un teléfono por su ID.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            phone_id (int): ID del teléfono

        Returns:
            TelefonoSchema: Teléfono encontrado

        Raises:
            HTTPException: Si el teléfono no existe
        """
        phone = get_phone_by_id(db, phone_id)
        if not phone:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Teléfono no encontrado"
            )

        return TelefonoSchema.model_validate(phone)

    def update_phone(
        self,
        db: Session, phone_id: int, phone_data: TelefonoUpdateRequest
    ) -> TelefonoSchema:
        """
        Actualiza un teléfono existente.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            phone_id (int): ID del teléfono a actualizar
            phone_data (TelefonoUpdateRequest): Datos a actualizar

        Returns:
            TelefonoSchema: Teléfono actualizado

        Raises:
            HTTPException: Si el teléfono no existe o hay errores
        """
        phone = get_phone_by_id(db, phone_id)
        if not phone:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Teléfono no encontrado"
            )

        try:
            # Actualizar solo los campos proporcionados
            if phone_data.tipo_telefono is not None:
                phone.tipo_telefono = phone_data.tipo_telefono
            if phone_data.numero is not None:
                phone.numero = phone_data.numero
            if phone_data.extension is not None:
                phone.extension = phone_data.extension
            if phone_data.verificado is not None:
                phone.verificado = phone_data.verificado
                if phone_data.verificado and phone.fecha_verificacion is None:
                    phone.fecha_verificacion = datetime.now()
            if phone_data.estado is not None:
                phone.estado = phone_data.estado

            phone.updated_at = datetime.now()
            updated_phone = update_phone(db, phone)
            return TelefonoSchema.model_validate(updated_phone)

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al actualizar el teléfono: {e!s}",
            )

    def delete_phone(self, db: Session, phone_id: int) -> None:
        """
        Elimina un teléfono de la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            phone_id (int): ID del teléfono a eliminar

        Raises:
            HTTPException: Si el teléfono no existe o hay errores
        """
        phone = get_phone_by_id(db, phone_id)
        if not phone:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Teléfono no encontrado"
            )

        try:
            deleted = delete_phone(db, phone_id)
            if not deleted:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="No se pudo eliminar el teléfono",
                )

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al eliminar el teléfono: {e!s}",
            )

    def get_phones_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
        local_proveedor_id: int | None = None,
        tipo_telefono: str | None = None,
        estado: str | None = None,
        verificado: bool | None = None,
    ) -> PaginatedTelefonosResponse:
        """
        Obtiene teléfonos paginados con filtros.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            page (int): Número de página
            limit (int): Límite de resultados por página
            cliente_id (int | None): Filtro por ID de cliente
            proveedor_id (int | None): Filtro por ID de proveedor
            local_proveedor_id (int | None): Filtro por ID de local
            tipo_telefono (str | None): Filtro por tipo de teléfono
            estado (str | None): Filtro por estado
            verificado (bool | None): Filtro por verificación

        Returns:
            PaginatedTelefonosResponse: Teléfonos paginados
        """
        try:
            phones, total_count = get_phones_with_filters(
                db=db,
                page=page,
                limit=limit,
                cliente_id=cliente_id,
                proveedor_id=proveedor_id,
                local_proveedor_id=local_proveedor_id,
                tipo_telefono=tipo_telefono,
                estado=estado,
                verificado=verificado,
            )

            # Calcular total de páginas
            total_pages = ceil(total_count / limit) if total_count > 0 else 0

            # Convertir a schemas
            phone_schemas = [TelefonoSchema.model_validate(phone) for phone in phones]

            return PaginatedTelefonosResponse(
                items=phone_schemas,
                page=page,
                limit=limit,
                total=total_count,
                total_pages=total_pages,
            )

        except Exception as e:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al obtener los teléfonos: {e!s}",
            )


def get_phone_service() -> IPhoneService:
    return PhoneService()
