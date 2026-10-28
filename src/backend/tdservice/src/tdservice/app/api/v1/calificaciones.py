
from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import Usuario
from tdservice.app.models.enums import AspectoCalificacionEnum
from tdservice.app.schemas.request.calificacion import (
    CalificacionTransaccionCreateRequest,
)
from tdservice.app.schemas.request.calificacion_app import (
    CalificacionAppCreateRequest,
    CalificacionAppUpdateRequest,
)
from tdservice.app.schemas.response.calificacion import (
    CalificacionPromedioSchema,
    CalificacionTransaccionResponse,
    CalificacionTransaccionStatusSchema,
)
from tdservice.app.schemas.response.calificacion_app import (
    CalificacionAppListSchema,
    CalificacionAppSchema,
    PaginatedCalificacionesResponse,
)
from tdservice.app.services.calificacion_app_service import get_calificacion_app_service
from tdservice.app.services.calificacion_service import get_calificacion_service
from tdservice.app.services.interfaces.calificacion_app_service import (
    ICalificacionAppService,
)
from tdservice.app.services.interfaces.calificacion_service import ICalificacionService

router = APIRouter(prefix="/calificaciones", tags=["calificaciones"])


@router.post(
    "/",
    response_model=CalificacionAppSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear calificación de la app",
    description="""
    Crea una nueva calificación/comentario de la aplicación.

    **Requiere autenticación JWT.**

    Permite a usuarios registrados calificar la aplicación con:
    - Puntuación de 1 a 5 estrellas
    - Comentario opcional
    - Aspecto específico a evaluar (métodos de pago, entrega, experiencia general)
    - Referencia opcional a una transacción

    El usuario debe estar autenticado para poder crear una calificación.
    """,
)
def create_calificacion(
    calificacion_data: CalificacionAppCreateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_app_service: ICalificacionAppService = Depends(get_calificacion_app_service),
) -> CalificacionAppSchema:
    """
    Crea una nueva calificación de la app.
    """
    return calificacion_app_service.create_calificacion(
        db, calificacion_data, current_user.id
    )


@router.get(
    "/my-calificaciones",
    response_model=list[CalificacionAppListSchema],
    status_code=status.HTTP_200_OK,
    summary="Obtener mis calificaciones",
    description="""
    Obtiene todas las calificaciones creadas por el usuario autenticado.

    **Requiere autenticación JWT.**

    Retorna una lista de todas las calificaciones que el usuario ha realizado,
    ordenadas por fecha de creación descendente (más recientes primero).
    """,
)
def get_my_calificaciones(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_app_service: ICalificacionAppService = Depends(get_calificacion_app_service),
) -> list[CalificacionAppListSchema]:
    """
    Obtiene todas las calificaciones del usuario autenticado.
    """
    return calificacion_app_service.get_my_calificaciones(db, current_user.id)


@router.get(
    "/usuario/mi-promedio",
    response_model=CalificacionPromedioSchema,
    status_code=status.HTTP_200_OK,
    summary="Promedio de calificaciones recibidas por el usuario autenticado",
    description="""
    Calcula el promedio y el total de las calificaciones que otros usuarios
    (contraparte de una transacción) le han dado al usuario autenticado.

    **Requiere autenticación JWT.**

    Si el usuario todavía no recibió calificaciones, retorna promedio 0.0 y
    total 0.
    """,
)
def get_mi_promedio_calificaciones(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_service: ICalificacionService = Depends(get_calificacion_service),
) -> CalificacionPromedioSchema:
    """Promedio de calificaciones recibidas por el usuario autenticado."""
    return calificacion_service.get_mi_promedio(db, current_user.id)


@router.get(
    "/",
    response_model=PaginatedCalificacionesResponse,
    status_code=status.HTTP_200_OK,
    summary="Listar calificaciones con filtros",
    description="""
    Lista calificaciones de la app con paginación y filtros opcionales.

    **Requiere autenticación JWT.**

    Soporta los siguientes filtros:
    - **page**: Número de página (default: 1)
    - **limit**: Cantidad de elementos por página (default: 10, máximo: 100)
    - **aspecto_evaluado**: Filtrar por aspecto específico (METODOS_PAGO, METODOS_ENTREGA, EXPERIENCIA_GENERAL)
    - **puntuacion_min**: Puntuación mínima (1-5)
    - **puntuacion_max**: Puntuación máxima (1-5)

    Las calificaciones se ordenan por fecha de creación descendente.
    """,
)
def get_calificaciones(
    page: int = Query(1, ge=1, description="Número de página"),
    limit: int = Query(10, ge=1, le=100, description="Resultados por página"),
    aspecto_evaluado: AspectoCalificacionEnum | None = Query(
        None, description="Filtrar por aspecto evaluado"
    ),
    puntuacion_min: int | None = Query(
        None, ge=1, le=5, description="Puntuación mínima"
    ),
    puntuacion_max: int | None = Query(
        None, ge=1, le=5, description="Puntuación máxima"
    ),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_app_service: ICalificacionAppService = Depends(get_calificacion_app_service),
) -> PaginatedCalificacionesResponse:
    """
    Lista calificaciones con filtros y paginación.
    """
    if (
        puntuacion_min is not None
        and puntuacion_max is not None
        and puntuacion_min > puntuacion_max
    ):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="puntuacion_min no puede ser mayor que puntuacion_max",
        )

    return calificacion_app_service.get_calificaciones_paginated(
        db=db,
        page=page,
        limit=limit,
        aspecto_evaluado=aspecto_evaluado,
        puntuacion_min=puntuacion_min,
        puntuacion_max=puntuacion_max,
    )


@router.get(
    "/transaccion/{transaccion_id}/status",
    response_model=CalificacionTransaccionStatusSchema,
    status_code=status.HTTP_200_OK,
    summary="Estado de calificación de una transacción",
    description="""
    Indica si el usuario autenticado ya calificó la transacción.

    **Requiere autenticación JWT.**

    Solo aplica a transacciones donde el usuario es cliente o proveedor.
    """,
)
def get_transaccion_calificacion_status(
    transaccion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_service: ICalificacionService = Depends(get_calificacion_service),
) -> CalificacionTransaccionStatusSchema:
    """Retorna si el usuario ya calificó la transacción."""
    ya_calificada = calificacion_service.ya_califico_transaccion(
        db, transaccion_id, current_user.id
    )
    return CalificacionTransaccionStatusSchema(ya_calificada=ya_calificada)


@router.post(
    "/transaccion",
    response_model=CalificacionTransaccionResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Calificar app y contraparte en una sola operación",
    description="""
    Registra la calificación de la app y de la contraparte asociadas a una
    transacción verificada.

    **Requiere autenticación JWT.**

    Reglas del flujo:
    - El usuario debe pertenecer a la transacción
    - Solo se puede calificar una vez por transacción y evaluador
    - La operación crea ambos registros de forma atómica
    """,
)
def create_transaccion_calificacion(
    calificacion_data: CalificacionTransaccionCreateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_service: ICalificacionService = Depends(get_calificacion_service),
) -> CalificacionTransaccionResponse:
    """Crea el paquete de calificación post-transacción."""

    return calificacion_service.create_transaccion_calificacion(
        db, calificacion_data, current_user, background_tasks
    )


@router.get(
    "/{calificacion_id}",
    response_model=CalificacionAppSchema,
    status_code=status.HTTP_200_OK,
    summary="Obtener calificación por ID",
    description="""
    Obtiene una calificación específica por su ID.

    **Requiere autenticación JWT.**

    Retorna todos los detalles de la calificación incluyendo:
    - ID de la calificación
    - ID del usuario que la creó
    - Puntuación
    - Comentario
    - Aspecto evaluado
    - Fecha de creación
    - ID de transacción (si está asociada)
    """,
)
def get_calificacion(
    calificacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_app_service: ICalificacionAppService = Depends(get_calificacion_app_service),
) -> CalificacionAppSchema:
    """
    Obtiene una calificación por su ID.
    """
    return calificacion_app_service.get_calificacion_by_id(db, calificacion_id)


@router.put(
    "/{calificacion_id}",
    response_model=CalificacionAppSchema,
    status_code=status.HTTP_200_OK,
    summary="Actualizar calificación",
    description="""
    Actualiza una calificación existente.

    **Requiere autenticación JWT.**

    **Permisos:**
    - Solo el usuario que creó la calificación puede actualizarla.

    **Campos actualizables:**
    - **puntuacion**: Nueva puntuación de 1 a 5 estrellas
    - **comentario**: Nuevo comentario
    - **aspecto_evaluado**: Nuevo aspecto a evaluar

    Todos los campos son opcionales, solo se actualizan los campos proporcionados.
    """,
)
def update_calificacion(
    calificacion_id: int,
    calificacion_data: CalificacionAppUpdateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_app_service: ICalificacionAppService = Depends(get_calificacion_app_service),
) -> CalificacionAppSchema:
    """
    Actualiza una calificación existente.
    """
    return calificacion_app_service.update_calificacion(
        db, calificacion_id, calificacion_data, current_user.id
    )


@router.delete(
    "/{calificacion_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar calificación",
    description="""
    Elimina permanentemente una calificación del sistema.

    **Requiere autenticación JWT.**

    **Permisos:**
    - Solo el usuario que creó la calificación puede eliminarla.

    **Precaución:** Esta operación es irreversible y elimina permanentemente
    la calificación y su comentario asociado.
    """,
)
def delete_calificacion(
    calificacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    calificacion_app_service: ICalificacionAppService = Depends(get_calificacion_app_service),
) -> None:
    """
    Elimina una calificación de la base de datos.
    """
    calificacion_app_service.delete_calificacion(db, calificacion_id, current_user.id)
