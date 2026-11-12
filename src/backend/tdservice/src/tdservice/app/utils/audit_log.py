import logging
from typing import Any

from fastapi import Request
from sqlalchemy import text
from sqlalchemy.orm import Session

logger = logging.getLogger(__name__)


def record_audit_log(
    db: Session,
    *,
    usuario_id: int | None,
    accion: str,
    tabla_afectada: str | None = None,
    registro_id: int | None = None,
    request: Request | None = None,
    ip_address: str | None = None,
    user_agent: str | None = None,
) -> None:
    """Registra un evento administrativo/seguridad en `log_actividad` sin romper la operación principal si falta la tabla en unit tests SQLite."""
    resolved_ip = ip_address
    resolved_ua = user_agent
    if request is not None:
        if resolved_ip is None:
            fwd = request.headers.get("x-forwarded-for")
            resolved_ip = (
                fwd.split(",")[0].strip()
                if fwd
                else (request.client.host if request.client else None)
            )
        if resolved_ua is None:
            resolved_ua = request.headers.get("user-agent")

    try:
        db.execute(
            text(
                """
                INSERT INTO log_actividad
                    (usuario_id, accion, tabla_afectada, registro_id, ip_address, user_agent)
                VALUES
                    (:usuario_id, :accion, :tabla_afectada, :registro_id, :ip_address, :user_agent)
                """
            ),
            {
                "usuario_id": usuario_id,
                "accion": accion[:100],
                "tabla_afectada": tabla_afectada[:50] if tabla_afectada else None,
                "registro_id": registro_id,
                "ip_address": resolved_ip[:45] if resolved_ip else None,
                "user_agent": resolved_ua,
            },
        )
    except Exception:
        logger.debug("No se pudo escribir log_actividad (%s)", accion, exc_info=True)


def query_audit_logs(
    db: Session,
    *,
    page: int = 1,
    limit: int = 25,
    accion: str | None = None,
    tabla_afectada: str | None = None,
) -> dict[str, Any]:
    """Consulta paginada sobre `log_actividad` unida con `usuarios.email`."""
    where_clauses: list[str] = []
    params: dict[str, Any] = {}
    if accion and accion.strip():
        where_clauses.append("l.accion ILIKE :accion")
        params["accion"] = f"%{accion.strip()}%"
    if tabla_afectada and tabla_afectada.strip():
        where_clauses.append("l.tabla_afectada = :tabla")
        params["tabla"] = tabla_afectada.strip()

    where_sql = ("WHERE " + " AND ".join(where_clauses)) if where_clauses else ""
    total = (
        db.execute(
            text(f"SELECT COUNT(*) FROM log_actividad l {where_sql}"),
            params,
        ).scalar()
        or 0
    )

    offset = (page - 1) * limit
    rows = db.execute(
        text(
            f"""
            SELECT l.id, l.usuario_id, u.email AS usuario_email,
                   l.accion, l.tabla_afectada, l.registro_id,
                   l.ip_address, l.user_agent, l.created_at
            FROM log_actividad l
            LEFT JOIN usuarios u ON u.id = l.usuario_id
            {where_sql}
            ORDER BY l.created_at DESC, l.id DESC
            LIMIT :limit OFFSET :offset
            """
        ),
        {**params, "limit": limit, "offset": offset},
    ).mappings().all()

    items = [
        {
            "id": row["id"],
            "usuario_id": row["usuario_id"],
            "usuario_email": row["usuario_email"],
            "accion": row["accion"],
            "tabla_afectada": row["tabla_afectada"],
            "registro_id": row["registro_id"],
            "ip_address": row["ip_address"],
            "user_agent": row["user_agent"],
            "created_at": (
                row["created_at"].isoformat()
                if hasattr(row["created_at"], "isoformat")
                else row["created_at"]
            ),
        }
        for row in rows
    ]
    total_pages = max(1, (total + limit - 1) // limit) if total else 0
    return {
        "items": items,
        "page": page,
        "limit": limit,
        "total": total,
        "total_pages": total_pages,
    }
