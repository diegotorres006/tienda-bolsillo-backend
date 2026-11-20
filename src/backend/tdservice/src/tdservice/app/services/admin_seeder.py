import logging
from datetime import datetime

from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.enums import EstadoUsuarioEnum, RolUsuarioEnum
from tdservice.app.models.Usuario import Usuario, UsuarioRol
from tdservice.app.utils.password import hash_password

logger = logging.getLogger("tdservice")


def seed_admin(email: str, password: str) -> None:
    db: Session = SessionLocal()
    try:
        existing = db.query(Usuario).filter(Usuario.email == email).first()
        if existing:
            return

        now = datetime.now()
        admin = Usuario(
            email=email,
            password_hash=hash_password(password),
            acepta_terminos=True,
            acepta_uso_datos=True,
            fecha_aceptacion_terminos=now,
            fecha_aceptacion_datos=now,
            email_verified=True,
            estado=EstadoUsuarioEnum.ACTIVO,
        )
        db.add(admin)
        db.flush()

        db.add(UsuarioRol(usuario_id=admin.id, rol=RolUsuarioEnum.ADMINISTRADOR, activo=True))
        db.commit()
        logger.info("Admin seed: cuenta administrativa local creada")
    except Exception:
        db.rollback()
        logger.error("Admin seed: error al crear la cuenta administrativa local")
    finally:
        db.close()
