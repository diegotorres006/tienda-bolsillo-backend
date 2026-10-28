from sqlalchemy.orm import Session, joinedload

from tdservice.app.models.CuentaDispositivo import CuentaDispositivo
from tdservice.app.models.Dispositivo import Dispositivo


def get_dispositivos_activos_por_usuarios(
    db: Session, usuario_ids: list[int]
) -> list[CuentaDispositivo]:
    """
    Asociaciones cuenta-dispositivo activas para estos usuarios, con el
    dispositivo (token FCM actual, plataforma) precargado.

    Fuente de verdad para el fanout de push: una cuenta marcada
    activo=False en un dispositivo no debe recibir nada ahí, aunque el
    dispositivo siga activo para otras cuentas que lo compartan (ver
    migración 103).
    """
    if not usuario_ids:
        return []
    return (
        db.query(CuentaDispositivo)
        .join(CuentaDispositivo.dispositivo)
        .filter(
            CuentaDispositivo.usuario_id.in_(usuario_ids),
            CuentaDispositivo.activo.is_(True),
            Dispositivo.fcm_token_actual.isnot(None),
        )
        .options(joinedload(CuentaDispositivo.dispositivo))
        .all()
    )
