import logging
from datetime import datetime

from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoPasswordResetEnum
from tdservice.app.models.PasswordReset import PasswordReset
from tdservice.app.models.Usuario import Usuario

logger = logging.getLogger(__name__)


def get_user_by_email(db: Session, email: str) -> Usuario | None:
    """
    Obtiene un usuario desde la base de datos mediante su correo electrónico.
    """
    return db.query(Usuario).filter(Usuario.email == email).first()


def create_password_reset(
    db: Session,
    usuario_id: int,
    email: str,
    code_hash: str,
    expires_at: datetime,
) -> PasswordReset:
    """
    Crea un nuevo registro de solicitud de reseteo de contrasena en la base de datos.
    """
    password_reset = PasswordReset(
        usuario_id=usuario_id,
        email=email,
        code_hash=code_hash,
        expires_at=expires_at,
        estado=EstadoPasswordResetEnum.ACTIVO,
    )

    db.add(password_reset)
    db.commit()
    db.refresh(password_reset)

    logger.info(
        "Created PasswordReset id=%s usuario_id=%s email=%s",
        password_reset.id,
        usuario_id,
        email,
    )

    return password_reset


def get_active_reset_tokens(db: Session, usuario_id: int) -> list[PasswordReset]:
    """
    Obtiene todos los tokens de reset activos (válidos) de un usuario.
    """
    return db.query(PasswordReset).filter(
        PasswordReset.usuario_id == usuario_id,
        PasswordReset.estado == EstadoPasswordResetEnum.ACTIVO,
        PasswordReset.used_at.is_(None),
    ).all()


def invalidate_all_reset_tokens(db: Session, usuario_id: int) -> None:
    """
    Invalida todos los tokens de reseteo de contrasena activos para un usuario.
    """
    reset_tokens = db.query(PasswordReset).filter(
        PasswordReset.usuario_id == usuario_id,
        PasswordReset.used_at.is_(None),
        PasswordReset.estado == EstadoPasswordResetEnum.ACTIVO,
    ).all()
    for token in reset_tokens:
        token.estado = EstadoPasswordResetEnum.INACTIVO

    db.commit()
    logger.info(
        "Invalidated %s reset tokens for usuario_id=%s",
        len(reset_tokens),
        usuario_id,
    )


def invalidate_other_reset_tokens(db: Session, usuario_id: int, exclude_id: int) -> None:
    """
    Invalida todos los tokens activos de un usuario excepto el indicado por exclude_id.
    """
    reset_tokens = db.query(PasswordReset).filter(
        PasswordReset.usuario_id == usuario_id,
        PasswordReset.id != exclude_id,
        PasswordReset.used_at.is_(None),
        PasswordReset.estado == EstadoPasswordResetEnum.ACTIVO,
    ).all()
    for token in reset_tokens:
        token.estado = EstadoPasswordResetEnum.INACTIVO

    db.commit()
    logger.info(
        "Invalidated %s other reset tokens for usuario_id=%s (excluded id=%s)",
        len(reset_tokens),
        usuario_id,
        exclude_id,
    )


def delete_password_reset_by_id(db: Session, reset_id: int) -> None:
    """
    Elimina (borra) un registro de PasswordReset por su id. Usado cuando el envío
    del email falla y queremos limpiar el token recién creado.
    """
    reset = db.query(PasswordReset).filter(PasswordReset.id == reset_id).first()
    if reset:
        db.delete(reset)
        db.commit()
        logger.info("Deleted PasswordReset id=%s", reset_id)
