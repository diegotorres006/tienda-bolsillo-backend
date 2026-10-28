from math import ceil

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models.CalificacionApp import CalificacionApp
from tdservice.app.models.enums import AspectoCalificacionEnum
from tdservice.app.repository.calificacion_app_repository import (
    create_calificacion,
    delete_calificacion,
    get_calificacion_by_id,
    get_calificacion_by_usuario_and_transaccion,
    get_calificaciones_by_usuario_id,
    get_calificaciones_with_filters,
    update_calificacion,
)
from tdservice.app.schemas.request.calificacion_app import (
    CalificacionAppCreateRequest,
    CalificacionAppUpdateRequest,
)
from tdservice.app.schemas.response.calificacion_app import (
    CalificacionAppListSchema,
    CalificacionAppSchema,
    PaginatedCalificacionesResponse,
)
from tdservice.app.services.interfaces.calificacion_app_service import (
    ICalificacionAppService,
)


class CalificacionAppService(ICalificacionAppService):
    """
    Servicio encargado de manejar las operaciones relacionadas con calificaciones de la app.
    """

    def create_calificacion(
        self,
        db: Session, calificacion_data: CalificacionAppCreateRequest, usuario_id: int
    ) -> CalificacionAppSchema:
        """
        Crea una nueva calificación de la app.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            calificacion_data (CalificacionAppCreateRequest): Datos de la calificación
            usuario_id (int): ID del usuario autenticado que crea la calificación

        Returns:
            CalificacionAppSchema: Calificación creada

        Raises:
            HTTPException: Si hay errores inesperados
        """
        if (
            calificacion_data.transaccion_id is not None
            and get_calificacion_by_usuario_and_transaccion(
                db, usuario_id, calificacion_data.transaccion_id
            )
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Ya existe una calificaci?n de la app para esta transacci?n",
            )

        try:
            calificacion = CalificacionApp(
                usuario_id=usuario_id,
                transaccion_id=calificacion_data.transaccion_id,
                puntuacion=calificacion_data.puntuacion,
                comentario=calificacion_data.comentario,
                tags=calificacion_data.tags,
                aspecto_evaluado=calificacion_data.aspecto_evaluado,
            )

            created_calificacion = create_calificacion(db, calificacion)
            return CalificacionAppSchema.model_validate(created_calificacion)

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al crear la calificación: {e!s}",
            )

    def get_calificacion_by_id(
        self,
        db: Session, calificacion_id: int
    ) -> CalificacionAppSchema:
        """
        Obtiene una calificación por su ID.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            calificacion_id (int): ID de la calificación

        Returns:
            CalificacionAppSchema: Calificación encontrada

        Raises:
            HTTPException: Si la calificación no existe
        """
        calificacion = get_calificacion_by_id(db, calificacion_id)
        if not calificacion:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Calificación no encontrada",
            )

        return CalificacionAppSchema.model_validate(calificacion)

    def update_calificacion(
        self,
        db: Session,
        calificacion_id: int,
        calificacion_data: CalificacionAppUpdateRequest,
        usuario_id: int,
    ) -> CalificacionAppSchema:
        """
        Actualiza una calificación existente.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            calificacion_id (int): ID de la calificación a actualizar
            calificacion_data (CalificacionAppUpdateRequest): Datos a actualizar
            usuario_id (int): ID del usuario autenticado

        Returns:
            CalificacionAppSchema: Calificación actualizada

        Raises:
            HTTPException: Si la calificación no existe o el usuario no tiene permisos
        """
        calificacion = get_calificacion_by_id(db, calificacion_id)
        if not calificacion:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Calificación no encontrada",
            )

        if calificacion.usuario_id != usuario_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado: solo puedes actualizar tus propias calificaciones",
            )

        try:
            if calificacion_data.puntuacion is not None:
                calificacion.puntuacion = calificacion_data.puntuacion

            if calificacion_data.comentario is not None:
                calificacion.comentario = calificacion_data.comentario

            if calificacion_data.aspecto_evaluado is not None:
                calificacion.aspecto_evaluado = calificacion_data.aspecto_evaluado

            updated_calificacion = update_calificacion(db, calificacion)
            return CalificacionAppSchema.model_validate(updated_calificacion)

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al actualizar la calificación: {e!s}",
            )

    def delete_calificacion(
        self,
        db: Session, calificacion_id: int, usuario_id: int
    ) -> None:
        """
        Elimina una calificación de la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            calificacion_id (int): ID de la calificación a eliminar
            usuario_id (int): ID del usuario autenticado

        Raises:
            HTTPException: Si la calificación no existe o el usuario no tiene permisos
        """
        calificacion = get_calificacion_by_id(db, calificacion_id)
        if not calificacion:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Calificación no encontrada",
            )

        if calificacion.usuario_id != usuario_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado: solo puedes eliminar tus propias calificaciones",
            )

        try:
            deleted = delete_calificacion(db, calificacion_id)
            if not deleted:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="No se pudo eliminar la calificación",
                )

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al eliminar la calificación: {e!s}",
            )

    def get_calificaciones_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        usuario_id: int | None = None,
        aspecto_evaluado: AspectoCalificacionEnum | None = None,
        puntuacion_min: int | None = None,
        puntuacion_max: int | None = None,
    ) -> PaginatedCalificacionesResponse:
        """
        Obtiene calificaciones paginadas con filtros.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            page (int): Número de página
            limit (int): Límite de resultados por página
            usuario_id (int | None): Filtro por ID de usuario
            aspecto_evaluado (AspectoCalificacionEnum | None): Filtro por aspecto
            puntuacion_min (int | None): Puntuación mínima
            puntuacion_max (int | None): Puntuación máxima

        Returns:
            PaginatedCalificacionesResponse: Calificaciones paginadas
        """
        try:
            calificaciones, total_count = get_calificaciones_with_filters(
                db=db,
                page=page,
                limit=limit,
                usuario_id=usuario_id,
                aspecto_evaluado=aspecto_evaluado,
                puntuacion_min=puntuacion_min,
                puntuacion_max=puntuacion_max,
            )

            total_pages = ceil(total_count / limit) if total_count > 0 else 0

            calificacion_schemas = [
                CalificacionAppListSchema.model_validate(cal) for cal in calificaciones
            ]

            return PaginatedCalificacionesResponse(
                items=calificacion_schemas,
                page=page,
                limit=limit,
                total=total_count,
                total_pages=total_pages,
            )

        except Exception as e:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al obtener las calificaciones: {e!s}",
            )

    def get_my_calificaciones(
        self,
        db: Session, usuario_id: int
    ) -> list[CalificacionAppListSchema]:
        """
        Obtiene todas las calificaciones creadas por el usuario autenticado.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            usuario_id (int): ID del usuario autenticado

        Returns:
            list[CalificacionAppListSchema]: Lista de calificaciones del usuario
        """
        try:
            calificaciones = get_calificaciones_by_usuario_id(db, usuario_id)
            return [
                CalificacionAppListSchema.model_validate(cal)
                for cal in calificaciones
            ]

        except Exception as e:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al obtener las calificaciones: {e!s}",
            )


def get_calificacion_app_service() -> ICalificacionAppService:
    return CalificacionAppService()
