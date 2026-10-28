import secrets
from datetime import datetime, timedelta

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.security import (
    get_password_hash,
    get_token_expiration,
)
from tdservice.app.models.DispositivoUsuario import DispositivoUsuario
from tdservice.app.models.enums import EstadoUsuarioEnum, RolUsuarioEnum
from tdservice.app.models.InvitacionLocal import InvitacionLocal
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.Usuario import Usuario, UsuarioRol
from tdservice.app.repository.refresh_token_repository import revoke_all_user_tokens
from tdservice.app.repository.user_repository import (
    create_password_reset,
    get_user_by_email,
    invalidate_other_reset_tokens,
)
from tdservice.app.schemas.response.store_member import (
    StoreMemberResetPasswordResponse,
    StoreMemberSchema,
    StoreMemberStatusSchema,
)
from tdservice.app.services.email_service import EmailService
from tdservice.app.services.interfaces.store_member_service import IStoreMemberService

INVITATION_EXPIRATION_HOURS = 72


class StoreMemberService(IStoreMemberService):
    """Cuentas delegadas por sucursal (Fase 2 / HU-2a): "dueño + miembros
    invitados", no gestión de empleados. Un local admite un solo miembro
    activo a la vez -- reemplazar operador es revocar + reinvitar."""

    def __init__(self, email_service: EmailService | None = None):
        self.email_service = email_service or EmailService()

    def get_status(self, db: Session, local: LocalProveedor) -> StoreMemberStatusSchema:
        miembro = local.miembro
        invitacion = (
            db.query(InvitacionLocal)
            .filter(InvitacionLocal.local_id == local.id)
            .first()
        )
        return StoreMemberStatusSchema(
            local_id=local.id,
            miembro=(
                StoreMemberSchema(
                    usuario_id=miembro.id,
                    local_id=local.id,
                    email=miembro.email,
                    activo=miembro.estado == EstadoUsuarioEnum.ACTIVO,
                )
                if miembro
                else None
            ),
            invitacion=invitacion,
        )

    def invite_member(
        self, db: Session, local: LocalProveedor, email: str, invited_by: Usuario
    ) -> InvitacionLocal:
        email = email.strip().lower()

        if local.miembro is not None:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                "Este local ya tiene una cuenta activa. Revócala antes de invitar a otra persona.",
            )

        # Alcance deliberadamente simple: un correo nuevo por invitación. Un
        # correo que ya tiene cuenta en la plataforma (dueño, cliente u otra
        # sucursal) usa "Cambiar de cuenta" en vez de fusionar identidades.
        if get_user_by_email(db, email) is not None:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                "Ese correo ya está registrado en Tienda Bolsillo. Usa un correo distinto para esta sucursal.",
            )

        # Reenviar reemplaza la invitación anterior en vez de acumular
        # tokens simultáneamente válidos (local_id es unique en BD).
        db.query(InvitacionLocal).filter(InvitacionLocal.local_id == local.id).delete()
        db.flush()

        invitacion = InvitacionLocal(
            local_id=local.id,
            email=email,
            token=secrets.token_urlsafe(32),
            invitado_por_usuario_id=invited_by.id,
            expires_at=datetime.now() + timedelta(hours=INVITATION_EXPIRATION_HOURS),
        )
        db.add(invitacion)
        db.commit()
        db.refresh(invitacion)

        self.email_service.send_store_member_invitation_email(
            email=email,
            token=invitacion.token,
            local_nombre=local.nombre_local or "tu local",
            expiration_hours=INVITATION_EXPIRATION_HOURS,
        )

        return invitacion

    def activate_member(
        self,
        db: Session,
        token: str,
        password: str,
        acepta_terminos: bool,
        acepta_uso_datos: bool,
    ) -> Usuario:
        if not acepta_terminos or not acepta_uso_datos:
            raise HTTPException(
                status.HTTP_400_BAD_REQUEST,
                "Debes aceptar los términos y el uso de datos para activar la cuenta.",
            )

        # with_for_update: si dos pestañas activan el mismo link a la vez,
        # solo una encuentra la fila y crea el Usuario; la otra simplemente
        # no la encuentra más abajo (idempotente, sin duplicar cuentas).
        invitacion = (
            db.query(InvitacionLocal)
            .filter(InvitacionLocal.token == token)
            .with_for_update()
            .first()
        )
        if invitacion is None:
            raise HTTPException(
                status.HTTP_404_NOT_FOUND,
                "Esta invitación ya no es válida. Pide al dueño del negocio que te envíe una nueva.",
            )
        if invitacion.is_expired():
            db.delete(invitacion)
            db.commit()
            raise HTTPException(
                status.HTTP_410_GONE,
                "Esta invitación expiró. Pide al dueño del negocio que te envíe una nueva.",
            )

        local_id = invitacion.local_id
        email = invitacion.email
        now = datetime.now()

        usuario = Usuario(
            email=email,
            password_hash=get_password_hash(password),
            local_operado_id=local_id,
            estado=EstadoUsuarioEnum.ACTIVO,
            email_verified=True,
            acepta_terminos=True,
            acepta_uso_datos=True,
            fecha_aceptacion_terminos=now,
            fecha_aceptacion_datos=now,
        )
        db.add(usuario)
        db.flush()

        db.add(
            UsuarioRol(usuario_id=usuario.id, rol=RolUsuarioEnum.PROVEEDOR, activo=True)
        )
        db.delete(invitacion)
        db.commit()
        db.refresh(usuario)
        return usuario

    def revoke_member(self, db: Session, local: LocalProveedor) -> None:
        miembro = local.miembro
        if miembro is None:
            raise HTTPException(
                status.HTTP_404_NOT_FOUND,
                "Este local no tiene una cuenta delegada activa.",
            )

        # INACTIVO ya cubre "staff deshabilitado por un admin" (ver comentario
        # en EstadoUsuarioEnum) -- get_current_user lo rechaza en cada
        # request, no solo al emitir el JWT.
        miembro.estado = EstadoUsuarioEnum.INACTIVO
        db.query(DispositivoUsuario).filter(
            DispositivoUsuario.usuario_id == miembro.id
        ).delete()
        revoke_all_user_tokens(db, miembro.id)
        db.commit()

    def reset_member_password(
        self, db: Session, local: LocalProveedor
    ) -> StoreMemberResetPasswordResponse:
        miembro = local.miembro
        if miembro is None:
            raise HTTPException(
                status.HTTP_404_NOT_FOUND,
                "Este local no tiene una cuenta delegada activa.",
            )

        code = f"{secrets.randbelow(900000) + 100000:06d}"
        expires_at = get_token_expiration()

        password_reset = create_password_reset(
            db=db,
            usuario_id=miembro.id,
            email=miembro.email,
            code_hash=get_password_hash(code),
            expires_at=expires_at,
        )
        invalidate_other_reset_tokens(db, miembro.id, exclude_id=password_reset.id)
        # La sesión activa del operador no debe sobrevivir a un reset que no
        # inició él -- mismo criterio que la revocación.
        revoke_all_user_tokens(db, miembro.id)
        db.commit()

        return StoreMemberResetPasswordResponse(code=code, expires_at=expires_at)


def get_store_member_service() -> IStoreMemberService:
    return StoreMemberService()
