"""
moderacion_repository.py — Acceso a datos para bloqueos y reportes entre usuarios.

Patrón: funciones puras (no clases), igual que chat_repository.
"""

from sqlalchemy import or_
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.models.Moderacion import BloqueoUsuario, ReporteUsuario

# ─────────────────────────────────────────────────────────────────────────────
# Bloqueos
# ─────────────────────────────────────────────────────────────────────────────

def is_blocked(db: Session, usuario_a_id: int, usuario_b_id: int) -> bool:
    """True si cualquiera de los dos bloqueó al otro."""
    return (
        db.query(BloqueoUsuario)
        .filter(
            or_(
                (BloqueoUsuario.usuario_id == usuario_a_id)
                & (BloqueoUsuario.bloqueado_usuario_id == usuario_b_id),
                (BloqueoUsuario.usuario_id == usuario_b_id)
                & (BloqueoUsuario.bloqueado_usuario_id == usuario_a_id),
            )
        )
        .first()
        is not None
    )


def get_bloqueo(db: Session, usuario_id: int, bloqueado_usuario_id: int) -> BloqueoUsuario | None:
    return (
        db.query(BloqueoUsuario)
        .filter(
            BloqueoUsuario.usuario_id == usuario_id,
            BloqueoUsuario.bloqueado_usuario_id == bloqueado_usuario_id,
        )
        .first()
    )


def create_bloqueo(
    db: Session,
    usuario_id: int,
    bloqueado_usuario_id: int,
    conversacion_id: int | None,
) -> BloqueoUsuario:
    existente = get_bloqueo(db, usuario_id, bloqueado_usuario_id)
    if existente:
        return existente

    bloqueo = BloqueoUsuario(
        usuario_id=usuario_id,
        bloqueado_usuario_id=bloqueado_usuario_id,
        conversacion_id=conversacion_id,
    )
    db.add(bloqueo)
    try:
        db.commit()
    except IntegrityError:
        # Dos requests concurrentes (doble tap, reintento) vieron ambas
        # get_bloqueo()=None antes de que ninguna insertara: la segunda
        # pisa el UNIQUE constraint. No es un error real -- el bloqueo que
        # quería crear esta llamada ya existe -- así que se trata como éxito.
        db.rollback()
        existente = get_bloqueo(db, usuario_id, bloqueado_usuario_id)
        if existente:
            return existente
        raise
    db.refresh(bloqueo)
    return bloqueo


def delete_bloqueo(db: Session, usuario_id: int, bloqueado_usuario_id: int) -> bool:
    bloqueo = get_bloqueo(db, usuario_id, bloqueado_usuario_id)
    if not bloqueo:
        return False
    db.delete(bloqueo)
    db.commit()
    return True


def list_bloqueados(db: Session, usuario_id: int) -> list[BloqueoUsuario]:
    return (
        db.query(BloqueoUsuario)
        .filter(BloqueoUsuario.usuario_id == usuario_id)
        .order_by(BloqueoUsuario.created_at.desc())
        .all()
    )


# ─────────────────────────────────────────────────────────────────────────────
# Reportes
# ─────────────────────────────────────────────────────────────────────────────

def create_reporte(
    db: Session,
    reportante_usuario_id: int,
    reportado_usuario_id: int,
    conversacion_id: int | None,
    motivo: str,
    descripcion: str | None,
    transaccion_id: int | None = None,
    origen: str = "REPORTE",
) -> ReporteUsuario:
    reporte = ReporteUsuario(
        reportante_usuario_id=reportante_usuario_id,
        reportado_usuario_id=reportado_usuario_id,
        conversacion_id=conversacion_id,
        transaccion_id=transaccion_id,
        motivo=motivo,
        descripcion=descripcion,
        origen=origen,
    )
    db.add(reporte)
    db.commit()
    db.refresh(reporte)
    return reporte


def list_reportes(db: Session, limit: int = 100) -> list[ReporteUsuario]:
    return (
        db.query(ReporteUsuario)
        .order_by(ReporteUsuario.created_at.desc())
        .limit(limit)
        .all()
    )
