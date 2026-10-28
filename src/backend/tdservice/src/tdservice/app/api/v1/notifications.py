"""
Endpoints de notificaciones persistentes del usuario autenticado.

GET  /notifications              → listar paginado (page, limit, unread_only)
PATCH /notifications/{id}/read   → marcar notificación como leída
PATCH /notifications/read-all    → marcar todas como leídas
"""

from datetime import datetime
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, ConfigDict
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import Usuario
from tdservice.app.services.interfaces.notificacion_service import INotificacionService
from tdservice.app.services.notificacion_service import get_notificacion_service

router = APIRouter(prefix="/notifications", tags=["notifications"])


class NotificacionSchema(BaseModel):
    id: int
    title: str
    body: str
    type: str
    data: Any | None = None
    target_route: str | None = None
    is_read: bool
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class PaginatedNotificationsResponse(BaseModel):
    """Schema de respuesta paginada para notificaciones."""

    items: list[NotificacionSchema]
    page: int
    limit: int
    total: int
    total_pages: int


class ReminderPreferencesResponse(BaseModel):
    recordatorios_cliente_activos: bool
    recordatorios_proveedor_activos: bool


class ReminderPreferencesUpdateRequest(BaseModel):
    recordatorios_cliente_activos: bool | None = None
    recordatorios_proveedor_activos: bool | None = None


@router.get(
    "/unread-count",
    summary="Número total de notificaciones no leídas del usuario",
)
def get_unread_count(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    notificacion_service: INotificacionService = Depends(get_notificacion_service),
) -> dict:
    count = notificacion_service.count_unread(db, current_user.id)
    return {"unread_count": count}


@router.get(
    "/preferences",
    response_model=ReminderPreferencesResponse,
    summary="Preferencias de recordatorios logísticos del usuario",
)
def get_reminder_preferences(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ReminderPreferencesResponse:
    # Releer entidad persistida para asegurar valores sincronizados.
    user = db.query(Usuario).filter(Usuario.id == current_user.id).first()
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Usuario no encontrado",
        )
    return ReminderPreferencesResponse(
        recordatorios_cliente_activos=user.recordatorios_cliente_activos,
        recordatorios_proveedor_activos=user.recordatorios_proveedor_activos,
    )


@router.patch(
    "/preferences",
    response_model=ReminderPreferencesResponse,
    summary="Actualizar preferencias de recordatorios logísticos",
)
def update_reminder_preferences(
    payload: ReminderPreferencesUpdateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ReminderPreferencesResponse:
    user = db.query(Usuario).filter(Usuario.id == current_user.id).first()
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Usuario no encontrado",
        )

    if payload.recordatorios_cliente_activos is not None:
        user.recordatorios_cliente_activos = payload.recordatorios_cliente_activos
    if payload.recordatorios_proveedor_activos is not None:
        user.recordatorios_proveedor_activos = payload.recordatorios_proveedor_activos

    db.commit()
    db.refresh(user)

    return ReminderPreferencesResponse(
        recordatorios_cliente_activos=user.recordatorios_cliente_activos,
        recordatorios_proveedor_activos=user.recordatorios_proveedor_activos,
    )


@router.get(
    "",
    response_model=PaginatedNotificationsResponse,
    summary="Listar notificaciones del usuario autenticado (paginado)",
)
def list_notifications(
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    unread_only: bool = False,
    types: list[str] = Query(default=[]),
    excluir_finalizadas: bool = Query(False),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    notificacion_service: INotificacionService = Depends(get_notificacion_service),
) -> PaginatedNotificationsResponse:
    items, total, total_pages = notificacion_service.list_for_user(
        db, current_user.id, page=page, limit=limit, unread_only=unread_only,
        types=types if types else None,
        excluir_finalizadas=excluir_finalizadas,
    )
    return PaginatedNotificationsResponse(
        items=items,
        page=page,
        limit=limit,
        total=total,
        total_pages=total_pages,
    )


@router.patch(
    "/read-all",
    summary="Marcar todas las notificaciones como leídas",
)
def mark_all_read(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    notificacion_service: INotificacionService = Depends(get_notificacion_service),
) -> dict:
    count = notificacion_service.mark_all_read(db, current_user.id)
    return {"status": "ok", "updated": count}


@router.patch(
    "/{notificacion_id}/read",
    summary="Marcar una notificación como leída",
)
def mark_read(
    notificacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    notificacion_service: INotificacionService = Depends(get_notificacion_service),
) -> dict:
    notificacion_service.mark_read(db, notificacion_id, current_user.id)
    return {"status": "ok"}
