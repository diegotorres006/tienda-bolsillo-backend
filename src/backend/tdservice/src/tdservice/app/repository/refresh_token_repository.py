from datetime import UTC, datetime
from uuid import UUID as PyUUID

from sqlalchemy.orm import Session

from tdservice.app.models.RefreshToken import RefreshToken

MAX_DISPOSITIVOS_POR_CUENTA = 3


def save_refresh_token(
    db: Session,
    usuario_id: int,
    token: str,
    expires_at: datetime,
    device_id: PyUUID | None = None,
) -> RefreshToken:
    record = RefreshToken(
        usuario_id=usuario_id,
        token_hash=RefreshToken.hash(token),
        expires_at=expires_at,
        device_id=device_id,
    )
    db.add(record)
    db.flush()
    return record


def enforce_device_cap(
    db: Session,
    usuario_id: int,
    device_id: PyUUID | None,
    max_devices: int = MAX_DISPOSITIVOS_POR_CUENTA,
) -> None:
    """Antes de emitir un refresh token nuevo: revoca la sesión anterior de
    este mismo dispositivo si la había (relogin no debe contar dos veces) y,
    si con el nuevo se supera `max_devices`, revoca las más antiguas (FIFO)
    hasta dejar espacio exactamente para una.

    No hace nada si `device_id` es None (login origen="pago_web", que no
    participa del tope -- ver migración 105). Bloquea las filas con
    `with_for_update()` para que dos logins concurrentes del mismo usuario
    no cuenten ambos "hay espacio" antes de que cualquiera confirme.
    """
    if device_id is None:
        return

    now = datetime.now(UTC)
    activos = (
        db.query(RefreshToken)
        .filter(
            RefreshToken.usuario_id == usuario_id,
            RefreshToken.revoked_at.is_(None),
            RefreshToken.expires_at > now,
            RefreshToken.device_id.is_not(None),
        )
        .order_by(RefreshToken.created_at.asc())
        .with_for_update()
        .all()
    )

    mismo_dispositivo = [t for t in activos if t.device_id == device_id]
    for token in mismo_dispositivo:
        token.revoked_at = now

    otros = [t for t in activos if t.device_id != device_id]
    exceso = len(otros) - (max_devices - 1)
    if exceso > 0:
        for token in otros[:exceso]:
            token.revoked_at = now

    db.flush()


def get_valid_refresh_token(db: Session, token: str) -> RefreshToken | None:
    """
    Obtiene y bloquea la fila del refresh token válido (SELECT FOR UPDATE).
    Si otra transacción ya la bloqueó, devuelve None en lugar de esperar,
    evitando que dos refreshes concurrentes con el mismo token ambos progresen.
    """
    now = datetime.now(UTC)
    token_hash = RefreshToken.hash(token)
    return (
        db.query(RefreshToken)
        .filter(
            RefreshToken.token_hash == token_hash,
            RefreshToken.revoked_at.is_(None),
            RefreshToken.expires_at > now,
        )
        .with_for_update(skip_locked=True)
        .first()
    )


def extend_refresh_token_expiry(
    db: Session,
    token: str,
    new_expires_at: datetime,
) -> bool:
    token_hash = RefreshToken.hash(token)
    record = (
        db.query(RefreshToken)
        .filter(RefreshToken.token_hash == token_hash)
        .first()
    )
    if record and record.revoked_at is None:
        record.expires_at = new_expires_at
        db.flush()
        return True
    return False


def revoke_refresh_token(db: Session, token: str) -> RefreshToken | None:
    token_hash = RefreshToken.hash(token)
    record = (
        db.query(RefreshToken)
        .filter(RefreshToken.token_hash == token_hash)
        .first()
    )
    if record and record.revoked_at is None:
        record.revoked_at = datetime.now(UTC)
        db.flush()
        return record
    return None


def revoke_all_user_tokens(db: Session, usuario_id: int) -> int:
    now = datetime.now(UTC)
    records = (
        db.query(RefreshToken)
        .filter(
            RefreshToken.usuario_id == usuario_id,
            RefreshToken.revoked_at.is_(None),
        )
        .all()
    )
    for record in records:
        record.revoked_at = now
    db.flush()
    return len(records)
