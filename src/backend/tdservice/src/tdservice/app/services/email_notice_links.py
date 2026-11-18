from datetime import UTC, datetime, timedelta
from fastapi import HTTPException
from jose import JWTError, ExpiredSignatureError, jwt
from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox

def notice_reference(notice):
    from tdservice.app.core.security import SECRET_KEY, ALGORITHM
    created=notice.created_at
    if created.tzinfo is None:
        created=created.replace(tzinfo=UTC)
    return jwt.encode({'type':'email_notice','notice_id':notice.id,'event_key':notice.event_key,
        'exp':int((created+timedelta(days=7)).timestamp())},SECRET_KEY,algorithm=ALGORITHM)

def resolve_notice(db,reference,user_id):
    from tdservice.app.core.security import SECRET_KEY, ALGORITHM
    from tdservice.app.services.business_registration_email import _MESSAGES
    try:
        payload=jwt.decode(reference,SECRET_KEY,algorithms=[ALGORITHM],options={'require_exp':True})
        if payload.get('type')!='email_notice' or type(payload.get('notice_id')) is not int:
            raise JWTError()
    except ExpiredSignatureError:
        raise HTTPException(410,'Este enlace expiró. Consulta el estado actual desde Mi Negocio.') from None
    except JWTError:
        raise HTTPException(400,'El enlace del aviso no es válido.') from None
    notice=db.get(BusinessEmailOutbox,payload['notice_id'])
    if notice is None or notice.event_key!=payload.get('event_key'):
        raise HTTPException(404,'Aviso no encontrado.')
    if notice.usuario_id!=user_id:
        raise HTTPException(403,'Abre este aviso con la cuenta que recibió el correo.')
    return {**({'local_id':notice.local_id} if notice.local_id is not None else {}),
        'section':_MESSAGES[notice.event][3],'solicitud_id':notice.solicitud_id,'event':notice.event}
