"""
Servicio de gestión de dispositivos FCM (multi-device, multi-cuenta).

Reglas:
  - Máximo MAX_DEVICES_PER_USER (5) dispositivos por usuario.
  - Al registrar el 6.°, eliminar el más antiguo (FIFO por created_at).
  - Un mismo token puede registrarse para varias cuentas a la vez (dispositivo
    compartido entre cuentas guardadas) -- no se libera de otros usuarios.
  - En logout, eliminar solo el token del dispositivo actual.

Desde la migración 103 (TICKET-1 de la iniciativa de identidad de
dispositivo), cada registro/desregistro hace un dual-write: además de
`dispositivos_usuario` (lo que sigue leyendo el envío de push hasta que
TICKET-3 migre ese código) se mantiene al día el modelo nuevo
`dispositivos` + `cuenta_dispositivo`, que separa la identidad del
dispositivo del valor del token FCM.
"""

import logging
from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.orm import Session

from tdservice.app.models.CuentaDispositivo import CuentaDispositivo
from tdservice.app.models.Dispositivo import Dispositivo
from tdservice.app.models.DispositivoUsuario import (
    MAX_DEVICES_PER_USER,
    DispositivoUsuario,
)
from tdservice.app.models.Usuario import Usuario
from tdservice.app.services.interfaces.fire_cloud_messaging import (
    IFireCloudMessagingService,
)

logger = logging.getLogger(__name__)


class FireCloudMessagingService(IFireCloudMessagingService):

    def register_device(
        self,
        db: Session,
        user: Usuario,
        fcm_token: str,
        platform: str,
        device_id: UUID | None = None,
    ) -> dict:
        """
        Registra (o actualiza) un dispositivo FCM para el usuario.
        - Si el token ya existe para este usuario: actualiza plataforma.
        - Si el token ya existe para otro usuario (dispositivo compartido
          entre cuentas guardadas): se deja intacto, y además se registra
          para este usuario -- ambas cuentas pueden recibir llamadas aquí.
        - Aplica límite de MAX_DEVICES_PER_USER eliminando los más antiguos.

        El insert/update es un upsert atómico (ON CONFLICT) y no un
        SELECT-then-INSERT: el cliente puede disparar varios registros del
        mismo (usuario_id, fcm_token) casi al mismo tiempo (varios triggers
        de re-registro de FCM en la app), y un SELECT-then-INSERT deja una
        ventana en la que dos requests concurrentes pasan el SELECT sin ver
        la fila del otro y el segundo INSERT revienta contra
        uq_dispositivos_usuario_fcm_token con un 500.
        """
        now = datetime.now()
        upsert_stmt = (
            pg_insert(DispositivoUsuario)
            .values(
                usuario_id=user.id,
                fcm_token=fcm_token,
                plataforma=platform,
                created_at=now,
                updated_at=now,
            )
            .on_conflict_do_update(
                # uq_dispositivos_usuario_fcm_token (migración 095) es un
                # CREATE UNIQUE INDEX, no un CONSTRAINT -- ON CONFLICT ON
                # CONSTRAINT exige una constraint real y falla con
                # "UndefinedObject" contra un índice único aunque tenga el
                # mismo nombre. index_elements sí funciona contra cualquier
                # índice único que cubra estas columnas.
                index_elements=[
                    DispositivoUsuario.usuario_id,
                    DispositivoUsuario.fcm_token,
                ],
                set_={"plataforma": platform, "updated_at": now},
            )
            .returning(DispositivoUsuario.id)
        )
        dispositivo_id = db.execute(upsert_stmt).scalar_one()
        logger.info(
            "fcm_device_upserted usuario_id=%s dispositivo_id=%s platform=%s",
            user.id, dispositivo_id, platform,
        )

        # Límite de dispositivos por usuario, aplicado DESPUÉS del upsert en
        # vez de antes: un conteo leído antes de una inserción concurrente
        # podía subestimar cuántos dispositivos iba a terminar teniendo el
        # usuario. Acá se cuenta la verdad post-upsert y se evictan los más
        # antiguos que sobren, sin tocar nunca el que se acaba de registrar.
        exceso = (
            db.query(DispositivoUsuario)
            .filter(DispositivoUsuario.usuario_id == user.id)
            .count()
        ) - MAX_DEVICES_PER_USER
        if exceso > 0:
            viejos = (
                db.query(DispositivoUsuario)
                .filter(
                    DispositivoUsuario.usuario_id == user.id,
                    DispositivoUsuario.id != dispositivo_id,
                )
                .order_by(DispositivoUsuario.created_at.asc())
                .limit(exceso)
                .all()
            )
            for viejo in viejos:
                logger.info(
                    "fcm_device_evicted usuario_id=%s device_id=%s (límite=%d)",
                    user.id, viejo.id, MAX_DEVICES_PER_USER,
                )
                db.delete(viejo)

        resolved_device_id = self._upsert_dispositivo_y_cuenta(
            db,
            usuario_id=user.id,
            fcm_token=fcm_token,
            platform=platform,
            device_id=device_id,
        )

        db.commit()
        return {
            "status": "ok",
            "dispositivo_id": dispositivo_id,
            "device_id": str(resolved_device_id),
        }

    def _upsert_dispositivo_y_cuenta(
        self,
        db: Session,
        *,
        usuario_id: int,
        fcm_token: str,
        platform: str,
        device_id: UUID | None,
    ) -> UUID:
        """
        Upsert atómico (ON CONFLICT) en `dispositivos` + `cuenta_dispositivo`.

        Si el cliente ya manda su propio `device_id` (instalación estable,
        ver TICKET-5), se usa como clave de conflicto y el token se
        actualiza in-place -- sobrevive a la rotación del token sin perder
        identidad de dispositivo. Si el cliente todavía no lo manda (app
        sin actualizar), se hace un mejor esfuerzo: se busca un
        `dispositivos` existente por el valor del token; si no hay
        ninguno, se genera un `device_id` nuevo. En ese caso el
        dispositivo queda sin continuidad estable ante una rotación de
        token futura -- misma limitación que tiene hoy `dispositivos_usuario`
        -- hasta que el cliente actualice y empiece a mandar su propio id.
        """
        now = datetime.now()

        if device_id is None:
            existente = (
                db.query(Dispositivo)
                .filter(Dispositivo.fcm_token_actual == fcm_token)
                .first()
            )
            device_id = existente.device_id if existente else uuid4()

        # Un token físico solo puede vivir en un dispositivo a la vez: si
        # por una rotación quedó registrado bajo otro device_id, se libera
        # ahí antes de asignarlo acá -- si no, el UNIQUE(fcm_token_actual)
        # de abajo rechazaría el upsert.
        db.execute(
            update(Dispositivo)
            .where(
                Dispositivo.fcm_token_actual == fcm_token,
                Dispositivo.device_id != device_id,
            )
            .values(fcm_token_actual=None, updated_at=now)
        )

        dispositivo_stmt = (
            pg_insert(Dispositivo)
            .values(
                device_id=device_id,
                plataforma=platform,
                fcm_token_actual=fcm_token,
                created_at=now,
                updated_at=now,
            )
            .on_conflict_do_update(
                index_elements=[Dispositivo.device_id],
                set_={
                    "plataforma": platform,
                    "fcm_token_actual": fcm_token,
                    "updated_at": now,
                },
            )
        )
        db.execute(dispositivo_stmt)

        cuenta_stmt = (
            pg_insert(CuentaDispositivo)
            .values(
                usuario_id=usuario_id,
                device_id=device_id,
                activo=True,
                created_at=now,
                updated_at=now,
            )
            .on_conflict_do_update(
                constraint="uq_cuenta_dispositivo",
                set_={"activo": True, "updated_at": now},
            )
        )
        db.execute(cuenta_stmt)

        return device_id

    def unregister_device(
        self,
        db: Session,
        user: Usuario,
        fcm_token: str,
        device_id: UUID | None = None,
    ) -> dict:
        """
        Elimina un dispositivo específico. Llamar en logout.
        Desactiva (no borra) la asociación en `cuenta_dispositivo`: el
        dispositivo puede seguir usándose para otras cuentas guardadas.
        """
        dispositivo = (
            db.query(DispositivoUsuario)
            .filter(
                DispositivoUsuario.fcm_token == fcm_token,
                DispositivoUsuario.usuario_id == user.id,
            )
            .first()
        )
        if dispositivo:
            db.delete(dispositivo)
            logger.info(
                "fcm_device_unregistered usuario_id=%s device_id=%s",
                user.id, dispositivo.id,
            )

        resuelto = device_id
        if resuelto is None:
            existente = (
                db.query(Dispositivo)
                .filter(Dispositivo.fcm_token_actual == fcm_token)
                .first()
            )
            resuelto = existente.device_id if existente else None

        if resuelto is not None:
            self.desactivar_cuenta_dispositivo(db, user.id, resuelto)

        db.commit()
        return {"status": "ok"}

    def desactivar_cuenta_dispositivo(
        self, db: Session, usuario_id: int, device_id: UUID
    ) -> dict:
        """
        Marca inactiva la asociación (usuario_id, device_id) en
        `cuenta_dispositivo` -- deja de recibir push ahí sin afectar otras
        cuentas que compartan el mismo dispositivo físico. No hace commit:
        el caller controla la transacción.

        Fuente de verdad única para "salir de una cuenta en este
        dispositivo": la usan `unregister_device` (logout completo, arriba),
        `PATCH /fcm/cuenta-dispositivo/desactivar` (cambio de cuenta sin
        cerrar sesión) y `POST /auth/logout`.
        """
        db.execute(
            update(CuentaDispositivo)
            .where(
                CuentaDispositivo.usuario_id == usuario_id,
                CuentaDispositivo.device_id == device_id,
            )
            .values(activo=False, updated_at=datetime.now())
        )
        return {"status": "ok"}

    # Compatibilidad con código legacy que llama update_user_fcm_token
    def update_user_fcm_token(
        self,
        db: Session, user: Usuario, fcm_token: str, platform: str
    ) -> dict:
        return self.register_device(db, user, fcm_token, platform)

    def clear_user_token(self, db: Session, user: Usuario) -> dict:
        """Legacy: elimina TODOS los dispositivos del usuario. No usar en producción normal."""
        db.query(DispositivoUsuario).filter(
            DispositivoUsuario.usuario_id == user.id
        ).delete()
        db.execute(
            update(CuentaDispositivo)
            .where(CuentaDispositivo.usuario_id == user.id)
            .values(activo=False, updated_at=datetime.now())
        )
        db.commit()
        return {"status": "ok"}


def get_fire_cloud_messaging_service() -> IFireCloudMessagingService:
    return FireCloudMessagingService()
