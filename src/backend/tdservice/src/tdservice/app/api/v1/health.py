from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import text
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db

router = APIRouter(tags=["Salud del Servicio"])


@router.get("/health", summary="Health check real con verificación a PostgreSQL")
def health_check(db: Session = Depends(get_db)):
    try:
        db.execute(text("SELECT 1")).scalar()
        bancos_count = db.execute(
            text("SELECT COUNT(*) FROM bancos WHERE estado = 'ACTIVO'")
        ).scalar()
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Base de datos no disponible",
        ) from exc

    return {
        "ok": True,
        "status": "operational",
        "database": "connected",
        "bancos_activos": int(bancos_count or 0),
    }
