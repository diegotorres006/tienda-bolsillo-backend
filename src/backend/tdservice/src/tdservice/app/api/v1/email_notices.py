from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session
from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user, require_permission
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice
from tdservice.app.services.business_email_outbox import retry_business_email

router=APIRouter(prefix='/email-notices', tags=['Historial de correos'])
def serialize(row, private=False):
    return dict(id=row.id,event=row.event,solicitud_id=row.solicitud_id,local_id=row.local_id,suscripcion_id=row.suscripcion_id,fecha_vencimiento=row.fecha_vencimiento,umbral=row.umbral,periodo=row.periodo,status=row.status,
        attempts=row.attempts if private else [{k:a[k] for k in ("at","outcome") if k in a} for a in row.attempts],provider_id=row.provider_id,created_at=row.created_at,updated_at=row.updated_at)

class ResolveNotice(BaseModel):
    reference: str=Field(min_length=20,max_length=2048)

@router.post('/resolve')
def resolve_email_notice(body: ResolveNotice, db: Session=Depends(get_db), user=Depends(get_current_user)):
    from tdservice.app.services.email_notice_links import resolve_notice
    return resolve_notice(db,body.reference,user.id)

@router.get('/my')
def own_notices(db: Session=Depends(get_db), user=Depends(get_current_user), limit: int=Query(50,ge=1,le=100)):
    return [serialize(row) for row in db.scalars(select(Notice).where(Notice.usuario_id==user.id).order_by(Notice.id.desc()).limit(limit))]

@router.get('/admin')
def admin_notices(db: Session=Depends(get_db), admin=Depends(require_permission('crm',AccionCLAD.LISTAR)), limit: int=Query(50,ge=1,le=100)):
    return [serialize(row,private=True) for row in db.scalars(select(Notice).order_by(Notice.id.desc()).limit(limit))]

class RetryNotice(BaseModel):
    reason: str=Field(min_length=10,max_length=300)
    confirmed_not_delivered: bool=False

@router.post('/admin/{notice_id}/retry',status_code=204)
def retry_notice(notice_id:int,body:RetryNotice,db:Session=Depends(get_db),admin=Depends(require_permission('crm',AccionCLAD.ACTUALIZAR))):
    retry_business_email(db,notice_id,admin.id,reason=body.reason,confirmed_not_delivered=body.confirmed_not_delivered)
