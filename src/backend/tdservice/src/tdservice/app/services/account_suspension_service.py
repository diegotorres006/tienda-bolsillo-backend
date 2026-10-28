import logging
from datetime import datetime

from sqlalchemy.orm import Session

from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.core.exceptions import (
    AccountDeletionBlockedError,
    AccountSuspensionBlockedError,
)
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.DispositivoUsuario import DispositivoUsuario
from tdservice.app.models.enums import EstadoUsuarioEnum
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.refresh_token_repository import revoke_all_user_tokens
from tdservice.app.services.account_deletion_service import AccountDeletionService
from tdservice.app.services.interfaces.account_suspension_service import (
    IAccountSuspensionService,
)

logger = logging.getLogger(__name__)


class AccountSuspensionService(IAccountSuspensionService):
    """Pausa reversible de una cuenta.

    A diferencia de la eliminación, no destruye ni anonimiza nada: el email, el
    password, el nivel de registro y todo el historial quedan intactos. Esa es
    exactamente la línea que separa suspender de eliminar, y la razón de que
    retomar la cuenta sea posible.
    """

    def suspend_account(self, db: Session, current_user: Usuario) -> None:
        cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
        proveedor = (
            db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()
        )

        # Se reusan las condiciones de la eliminación a propósito: pausar la
        # cuenta con una entrega en curso dejaría a la contraparte sin poder
        # completarla, igual que borrarla.
        deletion_service = AccountDeletionService()
        try:
            deletion_service.check_blocking_conditions(
                db, cliente, proveedor, accion="suspender"
            )
        except AccountDeletionBlockedError as exc:
            raise AccountSuspensionBlockedError(str(exc)) from exc

        proveedores_a_notificar, clientes_a_notificar = (
            deletion_service.auto_cancel_pending_activity(db, cliente, proveedor)
        )

        revoke_all_user_tokens(db, current_user.id)
        db.query(DispositivoUsuario).filter(
            DispositivoUsuario.usuario_id == current_user.id
        ).delete(synchronize_session=False)

        current_user.estado = EstadoUsuarioEnum.SUSPENDIDO_VOLUNTARIO
        current_user.fecha_suspension = datetime.now()
        current_user.fcm_token = None
        current_user.updated_at = datetime.now()

        db.commit()
        logger.info("Account suspended for usuario_id=%s", current_user.id)

        if proveedores_a_notificar or clientes_a_notificar:
            event_bus.publish(NotificationDispatchEvent(
                method="account_closed_cleanup_notify",
                args=(proveedores_a_notificar, clientes_a_notificar),
                needs_background_tasks=False,
            ))

    def reactivate_account(self, db: Session, usuario: Usuario) -> None:
        """Devuelve la cuenta a ACTIVO. La llama el login tras validar las
        credenciales, así que no revalida identidad por su cuenta."""
        if usuario.estado != EstadoUsuarioEnum.SUSPENDIDO_VOLUNTARIO:
            return

        usuario.estado = EstadoUsuarioEnum.ACTIVO
        usuario.fecha_suspension = None
        usuario.updated_at = datetime.now()
        logger.info("Account reactivated for usuario_id=%s", usuario.id)


def get_account_suspension_service() -> IAccountSuspensionService:
    return AccountSuspensionService()
