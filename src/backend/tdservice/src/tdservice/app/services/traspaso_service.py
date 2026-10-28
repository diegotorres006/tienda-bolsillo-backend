import logging
from datetime import datetime, timedelta

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.events import (
    NotificationDispatchEvent,
    PedidoActualizadoEvent,
    event_bus,
)
from tdservice.app.models.CadenaEscalamiento import CadenaEscalamiento
from tdservice.app.models.enums import (
    EstadoLocalEnum,
    EstadoOfertaEnum,
    EstadoSolicitudEnum,
    EstadoTraspasoEnum,
    TipoLocalEnum,
)
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import LocalProveedor, Proveedor
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.TraspasoSolicitud import TraspasoSolicitud
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.request_repository import (
    get_solicitud_by_id_for_update,
)
from tdservice.app.schemas.response.traspaso import (
    CadenaEscalamientoSchema,
    TraspasoSchema,
)
from tdservice.app.services.interfaces.traspaso_service import ITraspasoService

logger = logging.getLogger(__name__)

VENTANA_ACK_MINUTOS = 10


class TraspasoService(ITraspasoService):
    """Traslado de Solicitudes entre locales de la misma red (Fase 4 /
    HU-2c), inspirado en las escalation policies de PagerDuty/Opsgenie: una
    propuesta con ventana de tiempo, nunca "avisar y ya". Si nadie confirma,
    avanza sola por la cadena hasta un destino final garantizado."""

    # ---- helpers ---------------------------------------------------------

    def _nombre_local(self, local: LocalProveedor) -> str:
        return local.nombre_local or local.codigo_local

    def _usuario_de_local(self, local: LocalProveedor) -> int | None:
        """A quién le llega la notificación de este local: su miembro
        delegado si tiene uno, si no el dueño (que opera sus locales sin
        cuenta propia, típicamente la matriz)."""
        if local.miembro is not None:
            return local.miembro.id
        return local.proveedor.usuario_id

    def _puede_actuar_por_local(self, current_user: Usuario, local: LocalProveedor) -> bool:
        """El miembro delegado de ESE local puede actuar por él; el dueño
        puede actuar por cualquier local de su propia red (vista
        consolidada) -- pero un miembro de OTRO local, no."""
        if current_user.local_operado_id == local.id:
            return True
        return current_user.proveedor is not None and current_user.proveedor.id == local.proveedor_id

    def _pedido_sigue_disponible(self, traspaso: TraspasoSolicitud) -> bool:
        """El estado real del pedido prioriza sobre la coordinación interna
        (Brecha 7, caso borde): si el cliente ya aceptó otra oferta, o la
        Solicitud expiró, o -- para un traspaso de Oferta ya activa -- esa
        Oferta puntual dejó de ser ACTIVO, no tiene sentido seguir
        escalando ni permitir el ack."""
        if traspaso.solicitud.estado != EstadoSolicitudEnum.ACTIVO:
            return False
        if traspaso.oferta_id is not None:
            oferta = traspaso.oferta
            if oferta is None or oferta.estado != EstadoOfertaEnum.ACTIVO:
                return False
        return True

    def _build_schema(self, traspaso: TraspasoSolicitud) -> TraspasoSchema:
        return TraspasoSchema(
            id=traspaso.id,
            solicitud_id=traspaso.solicitud_id,
            solicitud_titulo=traspaso.solicitud.titulo,
            oferta_id=traspaso.oferta_id,
            origen_local_id=traspaso.origen_local_id,
            origen_local_nombre=self._nombre_local(traspaso.origen_local),
            destino_local_id=traspaso.destino_local_id,
            destino_local_nombre=self._nombre_local(traspaso.destino_local),
            estado=traspaso.estado,
            es_automatico=traspaso.es_automatico,
            expira_en=traspaso.expira_en,
            resuelto_en=traspaso.resuelto_en,
            created_at=traspaso.created_at,
        )

    def _locales_ordenados_por_alta(self, db: Session, proveedor_id: int) -> list[LocalProveedor]:
        return (
            db.query(LocalProveedor)
            .filter(LocalProveedor.proveedor_id == proveedor_id)
            .order_by(LocalProveedor.created_at.asc())
            .all()
        )

    def _resolver_cadena(self, db: Session, proveedor_id: int) -> list[int]:
        """Orden configurado por el dueño; si no configuró nada, deriva un
        orden por defecto: alta de las sucursales, matriz al final."""
        filas = (
            db.query(CadenaEscalamiento)
            .filter(CadenaEscalamiento.proveedor_id == proveedor_id)
            .order_by(CadenaEscalamiento.orden.asc())
            .all()
        )
        if filas:
            return [f.local_id for f in filas]

        locales = self._locales_ordenados_por_alta(db, proveedor_id)
        sucursales = [l.id for l in locales if l.tipo_local != TipoLocalEnum.MATRIZ]
        matrices = [l.id for l in locales if l.tipo_local == TipoLocalEnum.MATRIZ]
        return sucursales + matrices

    def _siguiente_eslabon(
        self, db: Session, proveedor_id: int, local_actual_id: int
    ) -> int | None:
        """El próximo local disponible después de `local_actual_id` en la
        cadena, saltando automáticamente los que tienen la recepción
        apagada (Brecha 9) -- mismo criterio que ya usa el matching por
        radio (`_locales_que_reciben`), no uno nuevo."""
        cadena = self._resolver_cadena(db, proveedor_id)
        if local_actual_id not in cadena:
            return None

        idx = cadena.index(local_actual_id)
        for candidato_id in cadena[idx + 1 :]:
            local = db.query(LocalProveedor).filter(LocalProveedor.id == candidato_id).first()
            if (
                local is not None
                and local.activo_recibir_solicitudes is not False
                and local.estado != EstadoLocalEnum.INACTIVO
            ):
                return candidato_id
        return None

    def _escalar_o_finalizar(self, db: Session, traspaso_previo: TraspasoSolicitud) -> None:
        """Se llama justo después de marcar `traspaso_previo` como
        DECLINADO o EXPIRADO. Si la Solicitud ya se resolvió por otro
        camino (el cliente aceptó otra oferta, o expiró), no hace nada --
        el estado real del pedido prioriza sobre la coordinación interna.
        Si no, avanza al siguiente eslabón o, si la cadena se agotó,
        sobreescribe el estado a SIN_ATENDER: nunca queda en limbo
        silencioso."""
        solicitud = traspaso_previo.solicitud
        if not self._pedido_sigue_disponible(traspaso_previo):
            # El traspaso murió pero el reclamo que dejó sobre la solicitud
            # (Brecha 5, ver crear_traspaso) no se limpia solo. Si el pedido
            # vuelve a ACTIVO más tarde (ej. liberar_reserva tras una
            # confirmación vencida), ese reclamo stale seguía bloqueando a
            # otros locales de la red hasta vencer por su cuenta, sin que
            # quedara ningún traspaso vivo detrás que lo justificara. Solo
            # se limpia si sigue apuntando a ESTE traspaso -- evita pisar un
            # reclamo más nuevo que haya dejado otro traspaso/reclamo en el
            # medio.
            if solicitud.reclamada_por_local_id == traspaso_previo.destino_local_id:
                solicitud.reclamada_por_local_id = None
                solicitud.reclamada_expira_en = None
                db.commit()
            return

        siguiente_local_id = self._siguiente_eslabon(
            db, traspaso_previo.proveedor_id, traspaso_previo.destino_local_id
        )

        if siguiente_local_id is None:
            traspaso_previo.estado = EstadoTraspasoEnum.SIN_ATENDER
            solicitud.reclamada_por_local_id = None
            solicitud.reclamada_expira_en = None
            db.commit()

            proveedor = (
                db.query(Proveedor).filter(Proveedor.id == traspaso_previo.proveedor_id).first()
            )
            if proveedor is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="transfer_unattended_notify",
                    args=(solicitud.id, [proveedor.usuario_id]),
                    needs_background_tasks=False,
                ))
            return

        now = datetime.now()
        nuevo = TraspasoSolicitud(
            solicitud_id=solicitud.id,
            oferta_id=traspaso_previo.oferta_id,
            proveedor_id=traspaso_previo.proveedor_id,
            origen_local_id=traspaso_previo.destino_local_id,
            destino_local_id=siguiente_local_id,
            estado=EstadoTraspasoEnum.PROPUESTO,
            es_automatico=True,
            creado_por_usuario_id=None,
            expira_en=now + timedelta(minutes=VENTANA_ACK_MINUTOS),
        )
        db.add(nuevo)
        solicitud.reclamada_por_local_id = siguiente_local_id
        solicitud.reclamada_expira_en = nuevo.expira_en
        db.commit()
        db.refresh(nuevo)

        destino_usuario_id = self._usuario_de_local(nuevo.destino_local)
        if destino_usuario_id is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="transfer_proposed_notify",
                args=(
                    solicitud.id,
                    nuevo.id,
                    [destino_usuario_id],
                    self._nombre_local(nuevo.origen_local),
                ),
                needs_background_tasks=False,
            ))

    # ---- API pública -------------------------------------------------

    def crear_traspaso(
        self,
        db: Session,
        solicitud_id: int,
        current_user: Usuario,
        destino_local_id: int,
        oferta_id: int | None = None,
    ) -> TraspasoSchema:
        proveedor = current_user.proveedor_operado
        if proveedor is None:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                "El usuario no tiene perfil de proveedor configurado",
            )

        origen_local_id = current_user.local_id_operado
        if origen_local_id is None:
            raise HTTPException(
                status.HTTP_409_CONFLICT, "El usuario no tiene un local configurado"
            )
        if destino_local_id == origen_local_id:
            raise HTTPException(
                status.HTTP_400_BAD_REQUEST,
                "El destino debe ser un local distinto al tuyo",
            )

        destino = (
            db.query(LocalProveedor).filter(LocalProveedor.id == destino_local_id).first()
        )
        if destino is None or destino.proveedor_id != proveedor.id:
            raise HTTPException(
                status.HTTP_404_NOT_FOUND, "El local de destino no pertenece a tu red"
            )

        # FOR UPDATE: el chequeo de "ya hay un traslado PROPUESTO" de abajo es
        # SELECT-then-INSERT sin ningún constraint de BD que lo respalde (a
        # diferencia de las ofertas, que sí tienen uq_ofertas_proveedor_
        # solicitud_viva). Sin este lock, dos operarios del mismo local
        # disparando "trasladar" a la vez (doble-tap, dos dispositivos)
        # podían crear dos TraspasoSolicitud PROPUESTO para la misma
        # solicitud, cada uno pisando reclamada_por_local_id/
        # reclamada_expira_en del otro y dejando dos locales destino
        # creyendo que pueden aceptar el mismo traslado.
        solicitud = get_solicitud_by_id_for_update(db, solicitud_id)
        if not solicitud:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Solicitud no encontrada")
        if solicitud.estado != EstadoSolicitudEnum.ACTIVO:
            raise HTTPException(
                status.HTTP_409_CONFLICT, "Este pedido ya no está disponible para trasladar"
            )

        if oferta_id is not None:
            # Escenario alternativo de la Brecha 7: trasladar una Oferta ya
            # activa, no solo la Solicitud antes de ofertar. Mismo criterio
            # de "modificable solo antes de aceptar" que ya usa
            # offer_service.py::update_offer.
            oferta = db.query(Oferta).filter(Oferta.id == oferta_id).first()
            if oferta is None or oferta.solicitud_id != solicitud_id:
                raise HTTPException(
                    status.HTTP_404_NOT_FOUND,
                    "La oferta no pertenece a esta solicitud",
                )
            if oferta.local_id != origen_local_id:
                raise HTTPException(
                    status.HTTP_403_FORBIDDEN,
                    "Esta oferta no la hizo tu local",
                )
            if oferta.estado != EstadoOfertaEnum.ACTIVO:
                raise HTTPException(
                    status.HTTP_409_CONFLICT,
                    "Solo se pueden trasladar ofertas en estado ACTIVO",
                )

        existente = (
            db.query(TraspasoSolicitud)
            .filter(
                TraspasoSolicitud.solicitud_id == solicitud_id,
                TraspasoSolicitud.proveedor_id == proveedor.id,
                TraspasoSolicitud.estado == EstadoTraspasoEnum.PROPUESTO,
            )
            .first()
        )
        if existente is not None:
            raise HTTPException(
                status.HTTP_409_CONFLICT, "Ya hay un traslado en curso para este pedido"
            )

        now = datetime.now()
        traspaso = TraspasoSolicitud(
            solicitud_id=solicitud_id,
            oferta_id=oferta_id,
            proveedor_id=proveedor.id,
            origen_local_id=origen_local_id,
            destino_local_id=destino_local_id,
            estado=EstadoTraspasoEnum.PROPUESTO,
            es_automatico=False,
            creado_por_usuario_id=current_user.id,
            expira_en=now + timedelta(minutes=VENTANA_ACK_MINUTOS),
        )
        db.add(traspaso)

        # Reutiliza el reclamo de la Brecha 5 para bloquear a un tercer
        # local mientras el traspaso sigue PROPUESTO -- el destino todavía
        # no lo tiene en su bandeja normal, pero tampoco queda libre.
        solicitud.reclamada_por_local_id = destino_local_id
        solicitud.reclamada_expira_en = traspaso.expira_en

        db.commit()
        db.refresh(traspaso)

        destino_usuario_id = self._usuario_de_local(traspaso.destino_local)
        if destino_usuario_id is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="transfer_proposed_notify",
                args=(
                    solicitud_id,
                    traspaso.id,
                    [destino_usuario_id],
                    self._nombre_local(traspaso.origen_local),
                ),
                needs_background_tasks=False,
            ))

        return self._build_schema(traspaso)

    def ack_traspaso(
        self, db: Session, traspaso_id: int, current_user: Usuario
    ) -> TraspasoSchema:
        traspaso = (
            db.query(TraspasoSolicitud).filter(TraspasoSolicitud.id == traspaso_id).first()
        )
        if traspaso is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Traslado no encontrado")
        if not self._puede_actuar_por_local(current_user, traspaso.destino_local):
            raise HTTPException(
                status.HTTP_403_FORBIDDEN, "No tienes permiso para confirmar este traslado"
            )

        # Si el traslado mueve una Oferta ya activa, bloqueamos esa fila
        # ANTES de _pedido_sigue_disponible (que la lee vía la relación, y
        # por el identity map de SQLAlchemy ve este mismo objeto ya
        # bloqueado). Sin este lock, el cliente podía aceptar la oferta
        # (accept_offer) justo entre ese chequeo y el UPDATE de
        # oferta.local_id de más abajo, y ack_traspaso terminaba
        # reasignando el local de una oferta que ya había quedado
        # RESERVADA por otro camino -- dejando al local equivocado a cargo
        # de la entrega de un pedido que ya no le correspondía.
        if traspaso.oferta_id is not None:
            db.query(Oferta).filter(
                Oferta.id == traspaso.oferta_id
            ).with_for_update().first()

        if not self._pedido_sigue_disponible(traspaso):
            raise HTTPException(
                status.HTTP_409_CONFLICT, "Este pedido ya no está disponible"
            )

        rows = (
            db.query(TraspasoSolicitud)
            .filter(
                TraspasoSolicitud.id == traspaso_id,
                TraspasoSolicitud.estado == EstadoTraspasoEnum.PROPUESTO,
            )
            .update(
                {"estado": EstadoTraspasoEnum.ACEPTADO, "resuelto_en": datetime.now()},
                synchronize_session=False,
            )
        )
        if rows == 0:
            db.rollback()
            raise HTTPException(status.HTTP_409_CONFLICT, "Este traslado ya fue resuelto")

        # Recién al confirmarse se reasigna la Oferta -- hasta acá seguía
        # siendo del local origen, "no aparece todavía como propia en la
        # bandeja del destino" (Brecha 7).
        if traspaso.oferta_id is not None:
            oferta = traspaso.oferta
            oferta.local_id = traspaso.destino_local_id
        db.commit()
        db.refresh(traspaso)

        origen_usuario_id = self._usuario_de_local(traspaso.origen_local)
        if origen_usuario_id is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="transfer_resolved_notify",
                args=(
                    traspaso.solicitud_id,
                    traspaso.id,
                    [origen_usuario_id],
                    f"{self._nombre_local(traspaso.destino_local)} aceptó tu traslado",
                ),
                needs_background_tasks=False,
            ))

        if traspaso.oferta_id is not None:
            # El cliente ya veía esta oferta -- el local que la atiende
            # cambió, así que su pantalla debe refrescar (mismo canal que
            # ya usa cualquier otro cambio de estado de oferta).
            oferta = traspaso.oferta
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=oferta.solicitud.cliente_id if oferta.solicitud else None,
                proveedor_id=oferta.proveedor_id,
                evento="oferta_trasladada",
                solicitud_id=traspaso.solicitud_id,
                oferta_id=oferta.id,
                estado_oferta=oferta.estado.value,
            ))

        return self._build_schema(traspaso)

    def declinar_traspaso(
        self, db: Session, traspaso_id: int, current_user: Usuario
    ) -> TraspasoSchema:
        traspaso = (
            db.query(TraspasoSolicitud).filter(TraspasoSolicitud.id == traspaso_id).first()
        )
        if traspaso is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Traslado no encontrado")
        if not self._puede_actuar_por_local(current_user, traspaso.destino_local):
            raise HTTPException(
                status.HTTP_403_FORBIDDEN, "No tienes permiso para declinar este traslado"
            )

        rows = (
            db.query(TraspasoSolicitud)
            .filter(
                TraspasoSolicitud.id == traspaso_id,
                TraspasoSolicitud.estado == EstadoTraspasoEnum.PROPUESTO,
            )
            .update(
                {"estado": EstadoTraspasoEnum.DECLINADO, "resuelto_en": datetime.now()},
                synchronize_session=False,
            )
        )
        db.commit()
        if rows == 0:
            raise HTTPException(status.HTTP_409_CONFLICT, "Este traslado ya fue resuelto")

        db.refresh(traspaso)

        origen_usuario_id = self._usuario_de_local(traspaso.origen_local)
        if origen_usuario_id is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="transfer_resolved_notify",
                args=(
                    traspaso.solicitud_id,
                    traspaso.id,
                    [origen_usuario_id],
                    f"{self._nombre_local(traspaso.destino_local)} no puede atender tu traslado",
                ),
                needs_background_tasks=False,
            ))

        # Escala de inmediato, sin esperar el timeout completo.
        self._escalar_o_finalizar(db, traspaso)

        return self._build_schema(traspaso)

    def listar_pendientes(
        self, db: Session, current_user: Usuario
    ) -> list[TraspasoSchema]:
        query = db.query(TraspasoSolicitud).filter(
            TraspasoSolicitud.estado == EstadoTraspasoEnum.PROPUESTO
        )

        if current_user.proveedor is not None:
            # Dueño: vista consolidada de toda su red.
            query = query.filter(TraspasoSolicitud.proveedor_id == current_user.proveedor.id)
        elif current_user.local_operado_id is not None:
            # Miembro: solo lo que le corresponde atender a su propio local.
            query = query.filter(
                TraspasoSolicitud.destino_local_id == current_user.local_operado_id
            )
        else:
            return []

        traspasos = query.order_by(TraspasoSolicitud.expira_en.asc()).all()
        return [self._build_schema(t) for t in traspasos]

    def escalar_o_cancelar_vencidos(self, db: Session) -> int:
        """Llamado por el job periódico -- no tiene BackgroundTasks
        disponible, por eso las notificaciones de este módulo corren
        sincrónicamente."""
        now = datetime.now()
        vencidos = (
            db.query(TraspasoSolicitud)
            .filter(
                TraspasoSolicitud.estado == EstadoTraspasoEnum.PROPUESTO,
                TraspasoSolicitud.expira_en <= now,
            )
            .all()
        )

        procesados = 0
        for traspaso in vencidos:
            try:
                nuevo_estado = (
                    EstadoTraspasoEnum.EXPIRADO
                    if self._pedido_sigue_disponible(traspaso)
                    else EstadoTraspasoEnum.CANCELADO
                )

                # Operación atómica condicional (misma técnica que el
                # reclamo de la Brecha 5): si un ack/decline manual ya
                # resolvió este traspaso entre el SELECT de arriba y este
                # UPDATE, rows == 0 y no se duplica el escalamiento.
                rows = (
                    db.query(TraspasoSolicitud)
                    .filter(
                        TraspasoSolicitud.id == traspaso.id,
                        TraspasoSolicitud.estado == EstadoTraspasoEnum.PROPUESTO,
                    )
                    .update(
                        {"estado": nuevo_estado, "resuelto_en": now},
                        synchronize_session=False,
                    )
                )
                db.commit()
                if rows == 0:
                    continue

                procesados += 1
                if nuevo_estado == EstadoTraspasoEnum.EXPIRADO:
                    db.refresh(traspaso)
                    self._escalar_o_finalizar(db, traspaso)
            except Exception:
                db.rollback()
                logger.warning(
                    "escalar_o_cancelar_vencidos: falló traspaso %s",
                    traspaso.id,
                    exc_info=True,
                )

        return procesados

    def get_cadena(self, db: Session, proveedor_id: int) -> list[CadenaEscalamientoSchema]:
        local_ids = self._resolver_cadena(db, proveedor_id)
        if not local_ids:
            return []
        locales = {
            l.id: l
            for l in db.query(LocalProveedor)
            .filter(LocalProveedor.id.in_(local_ids))
            .all()
        }
        return [
            CadenaEscalamientoSchema(
                local_id=lid, local_nombre=self._nombre_local(locales[lid]), orden=i
            )
            for i, lid in enumerate(local_ids)
            if lid in locales
        ]

    def set_cadena(
        self, db: Session, proveedor_id: int, local_ids: list[int]
    ) -> list[CadenaEscalamientoSchema]:
        todos = self._locales_ordenados_por_alta(db, proveedor_id)
        validos = {l.id for l in todos}

        vistos: set[int] = set()
        orden_final: list[int] = []
        for lid in local_ids:
            if lid not in validos:
                raise HTTPException(
                    status.HTTP_400_BAD_REQUEST,
                    f"El local {lid} no pertenece a este proveedor",
                )
            if lid in vistos:
                continue
            vistos.add(lid)
            orden_final.append(lid)

        # Los que el dueño no incluyó no quedan inalcanzables para el
        # escalamiento: se agregan al final, sucursales antes que matriz.
        faltantes = [l for l in todos if l.id not in vistos]
        orden_final.extend(l.id for l in faltantes if l.tipo_local != TipoLocalEnum.MATRIZ)
        orden_final.extend(l.id for l in faltantes if l.tipo_local == TipoLocalEnum.MATRIZ)

        db.query(CadenaEscalamiento).filter(
            CadenaEscalamiento.proveedor_id == proveedor_id
        ).delete()
        for i, lid in enumerate(orden_final):
            db.add(CadenaEscalamiento(proveedor_id=proveedor_id, local_id=lid, orden=i))
        db.commit()

        return self.get_cadena(db, proveedor_id)


def get_traspaso_service() -> ITraspasoService:
    return TraspasoService()
