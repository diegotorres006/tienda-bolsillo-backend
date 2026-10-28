import logging
import secrets
from datetime import datetime
from uuid import UUID

from sqlalchemy import or_
from sqlalchemy.orm import Session

from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.core.exceptions import AccountDeletionBlockedError
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.ClienteDireccion import ClienteDireccion
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.DispositivoUsuario import DispositivoUsuario
from tdservice.app.models.Documento import Documento
from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import (
    ESTADOS_ENTREGA_TERMINALES,
    EstadoClienteEnum,
    EstadoLocalEnum,
    EstadoOfertaEnum,
    EstadoProveedorEnum,
    EstadoSolicitudEnum,
    EstadoTransaccionEnum,
    EstadoUsuarioEnum,
)
from tdservice.app.models.Imagen import Imagen
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import LocalProveedor, Proveedor
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.SolicitudActualizacion import SolicitudActualizacionIdentidad
from tdservice.app.models.Telefono import Telefono
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.refresh_token_repository import revoke_all_user_tokens
from tdservice.app.repository.user_repository import invalidate_all_reset_tokens
from tdservice.app.services.image_retention_service import ImageRetentionService
from tdservice.app.services.interfaces.account_deletion_service import (
    IAccountDeletionService,
)
from tdservice.app.utils.password import hash_password

logger = logging.getLogger(__name__)

# Una oferta ACTIVO/EN_ESPERA todavía es "una oferta más sobre la mesa" --
# nadie la eligió, así que cancelarla sola al eliminar/suspender la cuenta no
# le rompe nada a nadie (ver auto_cancel_pending_activity). RESERVADA/
# ACEPTADA/EN_PROCESO significan que un cliente ya la eligió y está en medio
# del cobro: esas siguen bloqueando (ver check_blocking_conditions), mismo
# criterio que ya protegía una entrega en curso.
_AUTO_CANCELABLE_OFFER_STATES = frozenset(
    {EstadoOfertaEnum.ACTIVO, EstadoOfertaEnum.EN_ESPERA}
)
_ADJUDICATED_OFFER_STATES = frozenset(
    {
        EstadoOfertaEnum.RESERVADA,
        EstadoOfertaEnum.ACEPTADA,
        EstadoOfertaEnum.EN_PROCESO,
    }
)
_BLOCKING_TX_STATES = {EstadoTransaccionEnum.PENDIENTE}
# Una transacción VERIFICADO (pagada) cuya entrega todavía no llegó a un
# estado terminal también debe bloquear el borrado: si se anonimiza al
# cliente a mitad de una entrega en curso, el proveedor se queda sin poder
# completarla/confirmarla (el cliente anonimizado queda EstadoUsuarioEnum
# .INACTIVO y ya no puede autenticarse para confirmar recepción) y la
# transacción se queda huérfana con datos de contacto vacíos.
_ENTREGA_ESTADOS_TERMINALES = ESTADOS_ENTREGA_TERMINALES

# Inventario declarativo de PII. Vive acá, y no disperso dentro de cada método,
# porque el bug que esto corrige fue exactamente ese: se agregaron columnas
# personales (representante, cédula, foto, fecha de nacimiento) sin tocar la
# anonimización, y sobrevivieron al borrado durante varias migraciones.
# Al agregar una columna con datos personales, agregarla también a estas listas.
_CLIENTE_CAMPOS_PII = (
    "tipo_identificacion",
    "numero_identificacion",
    "primer_nombre",
    "segundo_nombre",
    "apellido_paterno",
    "apellido_materno",
    "fecha_nacimiento",
    "fecha_constitucion",
    "sexo",
    "edad",
    "tipo_identificacion_representante",
    "numero_identificacion_representante",
    "primer_nombre_representante",
    "segundo_nombre_representante",
    "apellido_paterno_representante",
    "apellido_materno_representante",
    "fecha_nacimiento_representante",
    "sexo_representante",
)

_PROVEEDOR_CAMPOS_PII = (
    "cedula",
    "nombre_comercial",
    "razon_social",
    "primer_nombre_representante",
    "segundo_nombre_representante",
    "apellido_paterno_representante",
    "apellido_materno_representante",
    "fecha_nacimiento_representante",
    "sexo_representante",
    "fecha_inicio_actividad_comercial",
    "vendedor_asignado",
)

# Los campos de calle de una dirección son PII; provincia_id/canton_id/
# parroquia_id no lo son y se conservan a propósito: la vista materializada
# kpi_tiempo_ciclo_ciudad_categoria deriva ciudad y provincia de este JOIN, y
# borrar la fila mandaría todo el historial del usuario a SIN_CIUDAD.
_CLIENTE_DIRECCION_CAMPOS_PII = (
    "calle_principal",
    "calle_secundaria",
    "numero_casa",
    "referencia",
)

_PLACEHOLDER = "ELIMINADO"

# Shadow fields de solicitudes_actualizacion_identidad: el mismo tipo de PII
# que ya se anula en clientes/proveedores, pero copiada en staging. Ninguna
# limpieza del perfil llega hasta acá -- por diseño, approve_solicitud NUNCA
# borra estos campos (quedan como registro de qué se aprobó), así que si no
# se anonimizan acá, la cédula y el nombre reales de una cuenta "eliminada"
# siguen legibles para siempre vía la consola de soporte.
_SOLICITUD_CLIENTE_CAMPOS_PII = (
    "pre_tipo_identificacion",
    "pre_numero_identificacion",
    "pre_fecha_nacimiento",
    "pre_primer_nombre",
    "pre_segundo_nombre",
    "pre_apellido_paterno",
    "pre_apellido_materno",
    "pre_sexo",
    "pre_tipo_identificacion_representante",
    "pre_numero_identificacion_representante",
    "pre_primer_nombre_representante",
    "pre_segundo_nombre_representante",
    "pre_apellido_paterno_representante",
    "pre_apellido_materno_representante",
    "pre_fecha_nacimiento_representante",
    "pre_sexo_representante",
)

_SOLICITUD_PROVEEDOR_CAMPOS_PII = (
    "pre_ruc",
    "pre_numero_identificacion",
)

# Precisión de vivienda (8 decimales) reducida a ~1 km: mantiene utilidad
# geográfica agregada sin permitir ubicar el domicilio de la persona.
_DECIMALES_COORDENADA_ANONIMA = 2


class AccountDeletionService(IAccountDeletionService):

    def delete_account(self, db: Session, current_user: Usuario) -> None:
        cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
        proveedor = db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()

        self.check_blocking_conditions(db, cliente, proveedor)
        proveedores_a_notificar, clientes_a_notificar = self.auto_cancel_pending_activity(
            db, cliente, proveedor
        )

        self._revoke_sessions(db, current_user.id)
        self._clear_devices(db, current_user.id)
        self._scrub_historial(db, cliente)
        self._purge_contact_data(db, cliente, proveedor)
        self._anonymize_profiles(db, cliente, proveedor)
        self._anonymize_identity_solicitudes(db, cliente, proveedor)
        self._anonymize_user(current_user)

        db.commit()
        logger.info("Account soft-deleted and anonymized for usuario_id=%s", current_user.id)

        if proveedores_a_notificar or clientes_a_notificar:
            event_bus.publish(NotificationDispatchEvent(
                method="account_closed_cleanup_notify",
                args=(proveedores_a_notificar, clientes_a_notificar),
                needs_background_tasks=False,
            ))

    def check_blocking_conditions(
        self,
        db: Session,
        cliente: Cliente | None,
        proveedor: Proveedor | None,
        accion: str = "eliminar",
    ) -> None:
        """Condiciones que impiden dar de baja la cuenta. `accion` existe
        porque la suspension voluntaria reusa exactamente estas mismas reglas
        y solo cambia el verbo del mensaje que ve el usuario.

        Pedidos activos y ofertas todavía no elegidas por nadie (ACTIVO/
        EN_ESPERA) YA NO bloquean acá -- se cancelan solos (ver
        `auto_cancel_pending_activity`). Lo que sigue bloqueando es dinero u
        ofertas ya adjudicadas: cancelar eso unilateralmente le rompe el
        flujo a una contraparte que ya está pagando/cobrando.
        """
        if cliente:
            if db.query(Transaccion).filter(
                Transaccion.cliente_id == cliente.id,
                Transaccion.estado.in_(_BLOCKING_TX_STATES),
            ).first():
                raise AccountDeletionBlockedError(
                    f"No puedes {accion} tu cuenta mientras tengas transacciones pendientes como cliente."
                )

            if self._has_entrega_en_curso(db, cliente_id=cliente.id):
                raise AccountDeletionBlockedError(
                    f"No puedes {accion} tu cuenta mientras tengas una entrega en curso como cliente."
                )

        if proveedor:
            if db.query(Transaccion).filter(
                Transaccion.proveedor_id == proveedor.id,
                Transaccion.estado.in_(_BLOCKING_TX_STATES),
            ).first():
                raise AccountDeletionBlockedError(
                    f"No puedes {accion} tu cuenta mientras tengas transacciones pendientes como proveedor."
                )

            if self._has_entrega_en_curso(db, proveedor_id=proveedor.id):
                raise AccountDeletionBlockedError(
                    f"No puedes {accion} tu cuenta mientras tengas una entrega en curso como proveedor."
                )

            if db.query(Oferta).filter(
                Oferta.proveedor_id == proveedor.id,
                Oferta.estado.in_(_ADJUDICATED_OFFER_STATES),
            ).first():
                raise AccountDeletionBlockedError(
                    f"No puedes {accion} tu cuenta mientras tengas ofertas en proceso de "
                    "cobro (un cliente ya las eligió y está pagando). Espera a que se "
                    "resuelvan; las que nadie eligió se cancelan solas."
                )

    def auto_cancel_pending_activity(
        self,
        db: Session,
        cliente: Cliente | None,
        proveedor: Proveedor | None,
    ) -> tuple[list[int], list[int]]:
        """Cancela en bloque los pedidos/ofertas que todavía no se
        convirtieron en un pago, para no obligar a cancelarlos uno por uno
        antes de poder eliminar/suspender la cuenta (con 50 pedidos y 100
        ofertas eso era impracticable). Devuelve los usuario_id de las
        contrapartes a notificar -- (proveedores por pedidos cancelados,
        clientes por ofertas retiradas) -- para avisarles DESPUÉS del commit,
        una vez que el cambio ya es definitivo.
        """
        proveedores_a_notificar: set[int] = set()
        clientes_a_notificar: set[int] = set()

        if cliente:
            solicitud_ids = [
                sid
                for (sid,) in db.query(Solicitud.id)
                .filter(
                    Solicitud.cliente_id == cliente.id,
                    Solicitud.estado == EstadoSolicitudEnum.ACTIVO,
                )
                .all()
            ]
            if solicitud_ids:
                # Las ofertas de otros negocios sobre estos pedidos quedan
                # huérfanas -- se cancelan junto con el pedido y se avisa a
                # cada proveedor afectado.
                ofertas_afectadas = (
                    db.query(Oferta.id, Proveedor.usuario_id)
                    .join(Proveedor, Proveedor.id == Oferta.proveedor_id)
                    .filter(
                        Oferta.solicitud_id.in_(solicitud_ids),
                        Oferta.estado.in_(_AUTO_CANCELABLE_OFFER_STATES),
                    )
                    .all()
                )
                oferta_ids = [oid for oid, _ in ofertas_afectadas]
                proveedores_a_notificar.update(uid for _, uid in ofertas_afectadas)

                if oferta_ids:
                    db.query(Oferta).filter(Oferta.id.in_(oferta_ids)).update(
                        {Oferta.estado: EstadoOfertaEnum.CANCELADA},
                        synchronize_session=False,
                    )
                db.query(Solicitud).filter(Solicitud.id.in_(solicitud_ids)).update(
                    {Solicitud.estado: EstadoSolicitudEnum.CANCELADA},
                    synchronize_session=False,
                )

        if proveedor:
            ofertas_propias = (
                db.query(Oferta.id, Oferta.solicitud_id)
                .filter(
                    Oferta.proveedor_id == proveedor.id,
                    Oferta.estado.in_(_AUTO_CANCELABLE_OFFER_STATES),
                )
                .all()
            )
            if ofertas_propias:
                oferta_ids = [oid for oid, _ in ofertas_propias]
                solicitud_ids_propias = {sid for _, sid in ofertas_propias}
                clientes_a_notificar.update(
                    uid
                    for (uid,) in db.query(Cliente.usuario_id)
                    .join(Solicitud, Solicitud.cliente_id == Cliente.id)
                    .filter(Solicitud.id.in_(solicitud_ids_propias))
                    .all()
                )
                db.query(Oferta).filter(Oferta.id.in_(oferta_ids)).update(
                    {Oferta.estado: EstadoOfertaEnum.CANCELADA},
                    synchronize_session=False,
                )

        return list(proveedores_a_notificar), list(clientes_a_notificar)

    def _has_entrega_en_curso(
        self,
        db: Session,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
    ) -> bool:
        """True si hay una transacción VERIFICADO (pagada) cuya entrega
        todavía no llegó a un estado terminal (COMPLETADA/CANCELADA)."""
        query = (
            db.query(Transaccion)
            .join(Entrega, Entrega.transaccion_id == Transaccion.id)
            .filter(
                Transaccion.estado == EstadoTransaccionEnum.VERIFICADO,
                Entrega.estado_entrega.notin_(_ENTREGA_ESTADOS_TERMINALES),
            )
        )
        if cliente_id is not None:
            query = query.filter(Transaccion.cliente_id == cliente_id)
        if proveedor_id is not None:
            query = query.filter(Transaccion.proveedor_id == proveedor_id)
        return query.first() is not None

    def _revoke_sessions(self, db: Session, usuario_id: int) -> None:
        revoked = revoke_all_user_tokens(db, usuario_id)
        invalidate_all_reset_tokens(db, usuario_id)
        logger.debug("Revoked %s refresh tokens for usuario_id=%s", revoked, usuario_id)

    def _clear_devices(self, db: Session, usuario_id: int) -> None:
        deleted = (
            db.query(DispositivoUsuario)
            .filter(DispositivoUsuario.usuario_id == usuario_id)
            .delete(synchronize_session=False)
        )
        logger.debug("Deleted %s devices for usuario_id=%s", deleted, usuario_id)

    def _scrub_historial(self, db: Session, cliente: Cliente | None) -> None:
        """Neutraliza la PII que quedó copiada dentro del historial y que
        ninguna limpieza del perfil alcanza: las fotos y las coordenadas
        grabadas en cada Solicitud, y el snapshot de receptor/dirección de
        cada Entrega.

        Solo aplica al rol de cliente: en una entrega, los datos del receptor
        son del cliente, así que al dar de baja a un proveedor esos campos son
        PII de la contraparte y no deben tocarse.
        """
        if not cliente:
            return

        # Las fotos de los pedidos sobrevivían a la baja: redondear la
        # coordenada anonimiza dónde vive el cliente, pero la foto de lo que
        # pidió -- y de lo que se vea alrededor -- seguía completa.
        fotos = ImageRetentionService().purgar_imagenes_de_cliente(db, cliente.id)

        solicitudes = db.query(Solicitud).filter(Solicitud.cliente_id == cliente.id).all()
        for solicitud in solicitudes:
            solicitud.latitud = round(solicitud.latitud, _DECIMALES_COORDENADA_ANONIMA)
            solicitud.longitud = round(solicitud.longitud, _DECIMALES_COORDENADA_ANONIMA)

        entregas = (
            db.query(Entrega)
            .join(Transaccion, Entrega.transaccion_id == Transaccion.id)
            .filter(Transaccion.cliente_id == cliente.id)
            .all()
        )
        for entrega in entregas:
            entrega.nombre_receptor = None
            entrega.telefono_receptor = None
            entrega.direccion_entrega = None

        logger.debug(
            "Scrubbed %s solicitudes, %s fotos and %s entregas for cliente_id=%s",
            len(solicitudes),
            fotos,
            len(entregas),
            cliente.id,
        )

    def _purge_contact_data(
        self,
        db: Session,
        cliente: Cliente | None,
        proveedor: Proveedor | None,
    ) -> None:
        """Borra las filas que son PII pura (teléfonos, documentos escaneados,
        direcciones de proveedor) y limpia in-place las direcciones de cliente.

        Se borran en vez de vaciarse porque todos sus campos son NOT NULL y
        ninguna otra tabla referencia su id. La excepción es ClienteDireccion,
        que sí es referenciada por Solicitud y por el KPI de ciudad.
        """
        if cliente:
            db.query(Telefono).filter(Telefono.cliente_id == cliente.id).delete(
                synchronize_session=False
            )
            db.query(Documento).filter(Documento.cliente_id == cliente.id).delete(
                synchronize_session=False
            )
            db.query(Direccion).filter(Direccion.cliente_id == cliente.id).delete(
                synchronize_session=False
            )

            for direccion in db.query(ClienteDireccion).filter(
                ClienteDireccion.cliente_id == cliente.id
            ):
                for campo in _CLIENTE_DIRECCION_CAMPOS_PII:
                    setattr(direccion, campo, _PLACEHOLDER)

        if proveedor:
            local_ids = [
                row.id
                for row in db.query(LocalProveedor.id).filter(
                    LocalProveedor.proveedor_id == proveedor.id
                )
            ]

            filtro_telefono = [Telefono.proveedor_id == proveedor.id]
            filtro_direccion = [Direccion.proveedor_id == proveedor.id]
            if local_ids:
                filtro_telefono.append(Telefono.local_proveedor_id.in_(local_ids))
                filtro_direccion.append(Direccion.local_proveedor_id.in_(local_ids))

            db.query(Telefono).filter(or_(*filtro_telefono)).delete(
                synchronize_session=False
            )
            db.query(Documento).filter(Documento.proveedor_id == proveedor.id).delete(
                synchronize_session=False
            )
            db.query(Direccion).filter(or_(*filtro_direccion)).delete(
                synchronize_session=False
            )

    def _anonymize_profiles(
        self,
        db: Session,
        cliente: Cliente | None,
        proveedor: Proveedor | None,
    ) -> None:
        imagenes_a_borrar: list[UUID] = []

        if cliente:
            for campo in _CLIENTE_CAMPOS_PII:
                setattr(cliente, campo, None)
            # codigo_cliente es NOT NULL + UNIQUE: no se puede anular, se
            # reemplaza por un valor derivado del id (único por construcción).
            cliente.codigo_cliente = f"{_PLACEHOLDER}-{cliente.id}"
            cliente.estado = EstadoClienteEnum.INACTIVO
            if cliente.foto_perfil_id:
                imagenes_a_borrar.append(cliente.foto_perfil_id)
                cliente.foto_perfil_id = None

        if proveedor:
            for campo in _PROVEEDOR_CAMPOS_PII:
                setattr(proveedor, campo, None)
            # ruc y codigo_proveedor son NOT NULL + UNIQUE. El RUC además está
            # limitado a 13 caracteres, de ahí el prefijo de una sola letra.
            proveedor.ruc = f"E{proveedor.id:012d}"
            proveedor.codigo_proveedor = f"{_PLACEHOLDER}-{proveedor.id}"
            proveedor.estado = EstadoProveedorEnum.INACTIVO
            if proveedor.foto_perfil_id:
                imagenes_a_borrar.append(proveedor.foto_perfil_id)
                proveedor.foto_perfil_id = None

            for local in db.query(LocalProveedor).filter(
                LocalProveedor.proveedor_id == proveedor.id
            ):
                local.nombre_local = None
                local.activo_recibir_solicitudes = False
                local.estado = EstadoLocalEnum.INACTIVO

        if imagenes_a_borrar:
            # Después de anular las FK, si no Postgres rechaza el DELETE.
            db.flush()
            db.query(Imagen).filter(Imagen.id.in_(imagenes_a_borrar)).delete(
                synchronize_session=False
            )

    def _anonymize_identity_solicitudes(
        self,
        db: Session,
        cliente: Cliente | None,
        proveedor: Proveedor | None,
    ) -> None:
        """Anonimiza (no borra) los shadow fields PII de toda solicitud de
        actualización de identidad que este perfil haya enviado, sin importar
        su estado (PENDIENTE/APROBADO/RECHAZADO). Se conserva la fila --
        id, estado, fechas, motivo_rechazo -- para que soporte siga viendo
        que hubo un proceso de verificación, solo que sin los datos reales.
        """
        if cliente:
            solicitudes = db.query(SolicitudActualizacionIdentidad).filter(
                SolicitudActualizacionIdentidad.cliente_id == cliente.id
            ).all()
            for solicitud in solicitudes:
                for campo in _SOLICITUD_CLIENTE_CAMPOS_PII:
                    setattr(solicitud, campo, None)

        if proveedor:
            solicitudes = db.query(SolicitudActualizacionIdentidad).filter(
                SolicitudActualizacionIdentidad.proveedor_id == proveedor.id
            ).all()
            for solicitud in solicitudes:
                for campo in _SOLICITUD_PROVEEDOR_CAMPOS_PII:
                    setattr(solicitud, campo, None)

    def _anonymize_user(self, usuario: Usuario) -> None:
        usuario.estado = EstadoUsuarioEnum.INACTIVO
        usuario.email = f"eliminado_{usuario.id}@deleted.com"
        usuario.numero_dactilar = None
        usuario.fcm_token = None
        usuario.email_verification_code = None
        usuario.code_expires_at = None
        # Invalidate password with an unguessable random hash
        usuario.password_hash = hash_password(secrets.token_hex(32))
        usuario.updated_at = datetime.now()


def get_account_deletion_service() -> IAccountDeletionService:
    return AccountDeletionService()
