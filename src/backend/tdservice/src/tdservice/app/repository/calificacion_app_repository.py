from sqlalchemy import desc, func
from sqlalchemy.orm import Session

from tdservice.app.models.CalificacionApp import CalificacionApp
from tdservice.app.models.enums import AspectoCalificacionEnum
from tdservice.app.utils.pagination import paginate


def create_calificacion(
    db: Session, calificacion: CalificacionApp, commit: bool = True
) -> CalificacionApp:
    """
    Crea una nueva calificación en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        calificacion (CalificacionApp): Instancia del modelo CalificacionApp a crear
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        CalificacionApp: Instancia de la calificación creada
    """
    db.add(calificacion)
    if commit:
        db.commit()
        db.refresh(calificacion)
    else:
        db.flush()
    return calificacion


def get_calificacion_by_id(
    db: Session, calificacion_id: int
) -> CalificacionApp | None:
    """
    Obtiene una calificación por su ID.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        calificacion_id (int): ID de la calificación a buscar

    Returns:
        CalificacionApp | None: Instancia de la calificación si existe, None si no
    """
    return (
        db.query(CalificacionApp)
        .filter(CalificacionApp.id == calificacion_id)
        .first()
    )


def get_calificacion_by_usuario_and_transaccion(
    db: Session, usuario_id: int, transaccion_id: int
) -> CalificacionApp | None:
    """
    Obtiene la calificación de app creada por un usuario para una transacción.
    """
    return (
        db.query(CalificacionApp)
        .filter(
            CalificacionApp.usuario_id == usuario_id,
            CalificacionApp.transaccion_id == transaccion_id,
        )
        .first()
    )


def update_calificacion(
    db: Session, calificacion: CalificacionApp, commit: bool = True
) -> CalificacionApp:
    """
    Actualiza una calificación existente en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        calificacion (CalificacionApp): Instancia de la calificación con los datos actualizados
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        CalificacionApp: Instancia de la calificación actualizada
    """
    if commit:
        db.commit()
        db.refresh(calificacion)
    else:
        db.flush()
    return calificacion


def delete_calificacion(db: Session, calificacion_id: int, commit: bool = True) -> bool:
    """
    Elimina una calificación de la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        calificacion_id (int): ID de la calificación a eliminar
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        bool: True si se eliminó correctamente, False si no se encontró
    """
    calificacion = (
        db.query(CalificacionApp)
        .filter(CalificacionApp.id == calificacion_id)
        .first()
    )
    if calificacion:
        db.delete(calificacion)
        if commit:
            db.commit()
        return True
    return False


def get_calificaciones_by_usuario_id(
    db: Session, usuario_id: int
) -> list[CalificacionApp]:
    """
    Obtiene todas las calificaciones creadas por un usuario.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        usuario_id (int): ID del usuario

    Returns:
        list[CalificacionApp]: Lista de calificaciones del usuario
    """
    return (
        db.query(CalificacionApp)
        .filter(CalificacionApp.usuario_id == usuario_id)
        .order_by(desc(CalificacionApp.created_at))
        .all()
    )


def get_calificaciones_with_filters(
    db: Session,
    page: int = 1,
    limit: int = 10,
    usuario_id: int | None = None,
    aspecto_evaluado: AspectoCalificacionEnum | None = None,
    puntuacion_min: int | None = None,
    puntuacion_max: int | None = None,
) -> tuple[list[CalificacionApp], int]:
    """
    Obtiene calificaciones paginadas con filtros aplicados.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        page (int): Número de página (default: 1)
        limit (int): Límite de resultados por página (default: 10)
        usuario_id (int | None): Filtro por ID de usuario
        aspecto_evaluado (AspectoCalificacionEnum | None): Filtro por aspecto evaluado
        puntuacion_min (int | None): Puntuación mínima
        puntuacion_max (int | None): Puntuación máxima

    Returns:
        tuple[list[CalificacionApp], int]: Tupla con (lista de calificaciones, total_count)
    """
    query = db.query(CalificacionApp)

    if usuario_id is not None:
        query = query.filter(CalificacionApp.usuario_id == usuario_id)

    if aspecto_evaluado is not None:
        query = query.filter(CalificacionApp.aspecto_evaluado == aspecto_evaluado)

    if puntuacion_min is not None:
        query = query.filter(CalificacionApp.puntuacion >= puntuacion_min)

    if puntuacion_max is not None:
        query = query.filter(CalificacionApp.puntuacion <= puntuacion_max)

    return paginate(query.order_by(desc(CalificacionApp.created_at)), page, limit)


def get_average_rating_by_aspect(
    db: Session, aspecto_evaluado: AspectoCalificacionEnum
) -> float | None:
    """
    Calcula el promedio de puntuación para un aspecto específico.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        aspecto_evaluado (AspectoCalificacionEnum): Aspecto a evaluar

    Returns:
        float | None: Promedio de puntuación o None si no hay calificaciones
    """
    result = (
        db.query(func.avg(CalificacionApp.puntuacion))
        .filter(CalificacionApp.aspecto_evaluado == aspecto_evaluado)
        .scalar()
    )
    return float(result) if result is not None else None


def count_calificaciones_by_usuario(db: Session, usuario_id: int) -> int:
    """
    Cuenta el total de calificaciones creadas por un usuario.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        usuario_id (int): ID del usuario

    Returns:
        int: Total de calificaciones del usuario
    """
    return (
        db.query(func.count(CalificacionApp.id))
        .filter(CalificacionApp.usuario_id == usuario_id)
        .scalar()
    )
