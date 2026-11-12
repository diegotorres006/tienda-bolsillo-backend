from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import require_permission
from tdservice.app.utils.audit_log import query_audit_logs

router = APIRouter(prefix="/admin/audit-logs", tags=["Auditoría y Seguridad"])


@router.get("", summary="Consultar bitácora de auditoría administrativa")
def get_audit_logs(
    page: int = Query(1, ge=1),
    limit: int = Query(25, ge=1, le=100),
    accion: str | None = Query(None),
    tabla_afectada: str | None = Query(None),
    db: Session = Depends(get_db),
    _: object = Depends(require_permission("bitacoras", AccionCLAD.LISTAR)),
):
    return query_audit_logs(
        db,
        page=page,
        limit=limit,
        accion=accion,
        tabla_afectada=tabla_afectada,
    )
