import logging
from datetime import datetime

from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.enums import EstadoUsuarioEnum, RolUsuarioEnum
from tdservice.app.models.Usuario import Usuario, UsuarioRol
from tdservice.app.utils.password import hash_password

logger = logging.getLogger("tdservice")

_ADMIN_EMAIL = "adigitalkiosko@gmail.com"
_ADMIN_PASSWORD = "DigitalKiosko123#"


def seed_admin() -> None:
    db: Session = SessionLocal()
    try:
        existing = db.query(Usuario).filter(Usuario.email == _ADMIN_EMAIL).first()
        if existing:
            return

        now = datetime.now()
        admin = Usuario(
            email=_ADMIN_EMAIL,
            password_hash=hash_password(_ADMIN_PASSWORD),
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
        logger.info("Admin seed: cuenta administrador creada (%s)", _ADMIN_EMAIL)
    except Exception as e:
        db.rollback()
        logger.error("Admin seed: error al crear cuenta admin: %s", e)
    finally:
        db.close()
