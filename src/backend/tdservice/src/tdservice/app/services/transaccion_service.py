import logging
import math
from datetime import date, datetime, timedelta
from decimal import Decimal

from fastapi import BackgroundTasks, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.events import (
    NotificationDispatchEvent,
    PedidoActualizadoEvent,
    event_bus,
)
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.core.permissions import get_active_roles, require_role
from tdservice.app.models.enums import (
    INSTRUCCION_POR_MOTIVO_ANULACION,
    METODOS_PAGO_CON_CUSTODIA,
    METODOS_PAGO_DISPONIBLES,
    EstadoCustodiaEnum,
    EstadoOfertaEnum,
    EstadoTransaccionEnum,
    MetodoPagoEnum,
    MotivoAnulacionEnum,
    RolUsuarioEnum,
)
from tdservice.app.models.ImagenTransferencia import ImagenTransferencia
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Transferencia import Transferencia
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.cliente_repository import get_cliente_by_usuario_id
from tdservice.app.repository.cuenta_repository import get_by_id as get_cuenta_by_id
from tdservice.app.repository.offer_repository import get_offer_by_id
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.repository.proveedor_repository import get_proveedor_by_usuario_id
from tdservice.app.repository.transaccion_repository import (
    anular,
    get_by_cliente_id,
    get_by_id,
    get_by_id_for_update,
    get_by_orden_id,
    get_imagen_by_transaccion_id,
    get_paginated_by_cliente_id,
    get_paginated_by_proveedor_id,
    register,
    save_imagen,
    update,
    update_imagen,
    verificar,
)
from tdservice.app.repository.transferencia_repository import (
    get_by_transaccion_id as get_transferencias_by_transaccion_id,
)
from tdservice.app.repository.transferencia_repository import (
    save as save_transferencia,
)
from tdservice.app.repository.transferencia_repository import (
    update as update_transferencia,
)
from tdservice.app.schemas.request.transaccion import (
    TransaccionCreateRequest,
    TransaccionUpdateRequest,
)
from tdservice.app.schemas.response.transaccion import (
    PaginatedTransaccionResponse,
    TransaccionResponse,
)
from tdservice.app.services.entrega_service import EntregaService
from tdservice.app.services.interfaces.transaccion_service import ITransaccionService
from tdservice.app.services.request_service import RequestService
from tdservice.app.utils.imagen_policy import campos_imagen, desde_base64
from tdservice.app.utils.money import money

logger = logging.getLogger(__name__)


def _validate_oferta_confirmada(db: Session, orden_id: int) -> None:
    """No se puede pagar un pedido que el proveedor todavía no confirmó.

    Es el candado que cierra el caso del pago en el local, que antes creaba la
    entrega sin que el negocio hubiera aceptado atenderlo.
    """
    oferta = get_offer_by_id(db, orden_id)
    if oferta is None:
        return

    if oferta.estado == EstadoOfertaEnum.RESERVADA:
        raise BussinesException(
            detail="El negocio todavía no confirma este pedido; espera su confirmación para pagar",
            status_code=status.HTTP_409_CONFLICT,
        )

    if oferta.estado != EstadoOfertaEnum.ACEPTADA:
        raise BussinesException(
            detail="Este pedido no está disponible para pago",
            status_code=status.HTTP_409_CONFLICT,
        )

    # El job expirar_reservas_vencidas corre cada minuto: sin este chequeo,
    # un pago que llega justo después de que el reloj de la ventana venció
    # (pero antes de que el job alcance a procesarlo) se aceptaba igual, y el
    # job podía liberar la reserva por debajo mientras la transacción seguía
    # validándose -- dejando un pago sin Entrega asociada.
    if (
        oferta.fecha_vencimiento_reserva is not None
        and oferta.fecha_vencimiento_reserva <= datetime.now()
    ):
        raise BussinesException(
            detail="La ventana de pago para este pedido venció. Espera a que se libere o contacta al negocio.",
            status_code=status.HTTP_409_CONFLICT,
        )


def _resolve_and_authorize_oferta_for_payment(
    db: Session, orden_id: int, cliente_id: int
) -> int:
    """Punto de entrada para registrar un pago NUEVO (create()): a
    diferencia de _validate_oferta_confirmada (reusada también en
    update_by_client, donde la transacción ya probó su dueño al crearse),
    acá `orden_id` es dato 100% controlado por el cliente y nunca se validó
    contra su identidad.

    Sin esto, cualquier cliente autenticado podía registrar un pago
    (incluso con CONTRAENTREGA, sin comprobante que revisar) para el
    orden_id de OTRO cliente -- eso avanzaba la oferta ajena real a
    EN_PROCESO/COMPLETADA, consolidaba (mataba) sus ofertas competidoras
    congeladas, y creaba la Entrega asociada bajo el cliente_id del
    atacante. Efectivamente, secuestraba un pedido ajeno.

    Devuelve el proveedor_id real de la oferta: es la única fuente de
    verdad para la transacción -- nunca el proveedor_id que manda el
    cliente en el body (ver TransaccionCreateRequest.proveedor_id, que
    tampoco se valida contra la oferta en ningún otro punto).
    """
    oferta = get_offer_by_id(db, orden_id)
    if oferta is None:
        raise BussinesException(
            detail="La oferta indicada no existe",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    if oferta.solicitud is None or oferta.solicitud.cliente_id != cliente_id:
        raise BussinesException(
            detail="No autorizado para pagar esta oferta",
            status_code=status.HTTP_403_FORBIDDEN,
        )
    _validate_oferta_confirmada(db, orden_id)
    return oferta.proveedor_id


def _validate_monto_matches_oferta(db: Session, orden_id: int, monto_total) -> None:
    """El monto declarado en una transacción ligada a una oferta aceptada
    debe coincidir exactamente con el total_final de esa oferta, para que
    el cliente no pueda declarar un monto distinto al pactado."""
    oferta = get_offer_by_id(db, orden_id)
    if oferta is None or oferta.total_final is None:
        return

    if money(monto_total) != money(oferta.total_final):
        raise BussinesException(
            detail="El monto_total no coincide con el total_final de la oferta aceptada",
            status_code=status.HTTP_400_BAD_REQUEST,
        )


def _limite_validacion(db: Session) -> datetime:
    """Hasta cuándo tiene el proveedor para revisar este comprobante.

    Era la única espera del ciclo sin plazo: con el dinero ya transferido,
    nadie estaba obligado a mirarlo nunca.
    """
    horas = int(get_valor(db, "pago_sla_validacion_horas", 24))
    return datetime.now() + timedelta(hours=horas)


def _detalle_anulacion(motivo: MotivoAnulacionEnum, nota: str | None) -> str:
    """Qué le decimos al cliente: la instrucción del motivo, más el detalle
    del negocio si lo dejó."""
    instruccion = INSTRUCCION_POR_MOTIVO_ANULACION.get(motivo, "")
    if nota:
        return f"{instruccion} {nota}".strip()
    return instruccion


def _validate_metodo_disponible(metodo: MetodoPagoEnum) -> None:
    """El enum declara métodos que todavía no tienen implementación.

    Aceptarlos degradaba al camino de transferencia: la transacción quedaba
    PENDIENTE esperando que el proveedor validara un comprobante que nadie
    había subido, y el cliente sin saber por qué su pago no avanzaba.
    """
    if metodo not in METODOS_PAGO_DISPONIBLES:
        raise BussinesException(
            detail=f"El método de pago '{metodo.value}' todavía no está disponible",
            status_code=status.HTTP_400_BAD_REQUEST,
        )


def _calcular_comision(db: Session, monto_total) -> Decimal:
    """Lo que le corresponde a la plataforma por este pedido.

    Se registra, no se cobra: mientras el dinero vaya directo del cliente al
    proveedor, la plataforma no tiene de dónde retenerlo. Queda anotado para
    que el día que exista custodia el monto ya esté calculado y auditable.
    """
    porcentaje = Decimal(str(get_valor(db, "comision_plataforma_porcentaje", 0)))
    if porcentaje <= 0:
        return Decimal(0)
    return money(Decimal(str(monto_total)) * porcentaje / Decimal(100))


def _validate_cuentas(db, cuenta_origen_id: int | None, cuenta_destino_id: int):
    """Verifica que la cuenta destino exista, y la de origen si se envió."""
    if cuenta_origen_id is not None:
        origen = get_cuenta_by_id(db, cuenta_origen_id)
        if not origen:
            raise BussinesException(
                detail=f"Cuenta de origen {cuenta_origen_id} no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )
    destino = get_cuenta_by_id(db, cuenta_destino_id)
    if not destino:
        raise BussinesException(
            detail=f"Cuenta de destino {cuenta_destino_id} no encontrada",
            status_code=status.HTTP_404_NOT_FOUND,
        )


class TransaccionService(ITransaccionService):

    def _is_transaccion_visible_for_user(
        self,
        db: Session,
        transaccion: Transaccion,
        current_user: Usuario,
    ) -> bool:
        cliente = get_cliente_by_usuario_id(db, current_user.id)
        if cliente is not None and transaccion.cliente_id == cliente.id:
            return True

        proveedor = get_proveedor_by_usuario_id(db, current_user.id)
        return bool(proveedor is not None and transaccion.proveedor_id == proveedor.id)

    def es_vista_como_proveedor(
        self, db: Session, transaccion: Transaccion, current_user: Usuario
    ) -> bool:
        """El proveedor nunca debe recibir el código de confirmación de
        entrega en la respuesta: si lo viera podría marcar la entrega como
        completada sin que el cliente se lo haya dado. Prioriza cliente
        para cuentas que pudieran calzar en ambos roles."""
        cliente = get_cliente_by_usuario_id(db, current_user.id)
        if cliente is not None and transaccion.cliente_id == cliente.id:
            return False
        proveedor = get_proveedor_by_usuario_id(db, current_user.id)
        return bool(proveedor is not None and transaccion.proveedor_id == proveedor.id)

    @staticmethod
    def _ocultar_codigo_entrega(
        response: TransaccionResponse,
    ) -> TransaccionResponse:
        response.codigo_verificacion = None
        if response.entrega is not None:
            response.entrega.codigo_confirmacion = None
        return response

    def _verificar_y_avanzar(
        self, db: Session, transaccion: Transaccion
    ) -> Transaccion:
        """Marca la transacción como VERIFICADO, crea su Entrega y avanza
        la oferta a EN_PROCESO. No hace commit: el caller controla la
        transacción SQL (y su rollback ante error)."""
        transaccion.fecha_limite_validacion = None
        transaccion = verificar(db, transaccion, commit=False)
        EntregaService().create_for_transaccion(db, transaccion, commit=False)
        if transaccion.orden_id is not None:
            RequestService()._avanzar_estado_pedido(
                db, transaccion.orden_id, EstadoOfertaEnum.EN_PROCESO
            )
            # Punto de no retorno: recién aquí las competidoras congeladas
            # dejan de ser recuperables.
            RequestService().consolidar_reserva(db, transaccion.orden_id)
        return transaccion

    # ── CREAR (solo CLIENTE_FINAL) ──────────────────────────────────────
    def create(
        self,
        db: Session,
        data: TransaccionCreateRequest,
        current_user: Usuario,
        cliente_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        require_role(
            current_user,
            RolUsuarioEnum.CLIENTE_FINAL,
            "Solo los clientes pueden registrar transacciones",
        )

        # proveedor_id real de la oferta, no el que mande el cliente en el
        # body -- ver _resolve_and_authorize_oferta_for_payment. Sin
        # orden_id no hay oferta de la que derivarlo (caso hoy no usado por
        # el flujo real de pedir/pagar/recibir, que siempre paga sobre una
        # oferta aceptada); en ese caso no queda más remedio que confiar en
        # el valor del cliente, igual que antes de este fix.
        proveedor_id = data.proveedor_id

        if data.orden_id is not None:
            existing = get_by_orden_id(db, data.orden_id)
            if existing:
                raise BussinesException(
                    detail="Ya existe una transacción para esta orden",
                    status_code=status.HTTP_409_CONFLICT,
                )
            proveedor_id = _resolve_and_authorize_oferta_for_payment(
                db, data.orden_id, cliente_id
            )
            _validate_monto_matches_oferta(db, data.orden_id, data.monto_total)

        # Validar las cuentas ANTES de escribir nada: si esto falla, la
        # transacción y su comprobante no deben quedar a medio registrar.
        if data.transferencia is not None:
            _validate_cuentas(
                db, data.transferencia.cuenta_origen_id, data.transferencia.cuenta_destino_id
            )

        metodo_pago = MetodoPagoEnum(data.metodo_pago)
        _validate_metodo_disponible(metodo_pago)

        transaccion = Transaccion(
            orden_id=data.orden_id,
            cliente_id=cliente_id,
            proveedor_id=proveedor_id,
            monto_total=data.monto_total,
            metodo_pago=metodo_pago,
            comision_plataforma=_calcular_comision(db, data.monto_total),
            # El dinero solo entra en custodia si cobra la plataforma; hoy va
            # directo del cliente al proveedor.
            estado_custodia=(
                EstadoCustodiaEnum.RETENIDO
                if metodo_pago in METODOS_PAGO_CON_CUSTODIA
                else EstadoCustodiaEnum.SIN_CUSTODIA
            ),
            intentos_comprobante=1 if data.contenido_base64 else 0,
            fecha_limite_validacion=(
                _limite_validacion(db) if data.contenido_base64 else None
            ),
            fecha_pago=data.fecha_pago,
            estado=EstadoTransaccionEnum.PENDIENTE,
        )

        # Todo lo siguiente se confirma en un solo commit: si cualquier paso
        # falla, no debe quedar una transacción o comprobante huérfano (ver
        # bug donde el comprobante fallaba pero la transacción ya había
        # quedado registrada, sacando la oferta de "pendientes de pago").
        try:
            transaccion = register(db, transaccion, commit=False)

            # Guardar la foto del comprobante de transferencia (no aplica a
            # pago en el local, donde no existe comprobante que adjuntar).
            if data.contenido_base64:
                imagen = ImagenTransferencia(
                    **campos_imagen(data.contenido_base64),
                    transaccion_id=transaccion.id,
                )
                save_imagen(db, imagen, commit=False)

            if data.transferencia is not None:
                transferencia = Transferencia(
                    cuenta_origen_id=data.transferencia.cuenta_origen_id,
                    cuenta_destino_id=data.transferencia.cuenta_destino_id,
                    transaccion_id=transaccion.id,
                    referencia=data.transferencia.referencia,
                )
                save_transferencia(db, transferencia, commit=False)

            # Pago en el local: no existe comprobante que el proveedor deba
            # revisar, así que la transacción se verifica de una vez, se crea
            # la Entrega y la oferta avanza a EN_PROCESO en el mismo request
            # — el pedido nunca pasa por la pestaña "Cobra".
            if transaccion.metodo_pago == MetodoPagoEnum.CONTRAENTREGA:
                transaccion = self._verificar_y_avanzar(db, transaccion)

            db.commit()
        except IntegrityError as e:
            db.rollback()
            # El chequeo "ya existe una transacción para esta orden" de
            # arriba es SELECT-then-INSERT: dos comprobantes concurrentes
            # (misma cuenta de cliente, dos dispositivos) pueden pasarlo
            # ambos antes de que cualquiera confirme.
            # `uq_transacciones_orden_id` (migración 106) es la red de
            # seguridad a nivel de dato.
            error_msg = str(e.orig) if hasattr(e, "orig") else str(e)
            if "uq_transacciones_orden_id" in error_msg:
                raise BussinesException(
                    detail="Ya existe una transacción para esta orden",
                    status_code=status.HTTP_409_CONFLICT,
                )
            raise
        except Exception:
            db.rollback()
            raise

        transaccion_creada = get_by_id(db, transaccion.id)
        if transaccion_creada is None:
            raise BussinesException(
                detail="Error interno: la transacción no pudo recuperarse tras crearse",
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            )
        transaccion = transaccion_creada

        # El badge de "Cobra" del proveedor y la tab del cliente cambian con
        # esto: sin el evento, ambos esperaban al push o al poll de 30s.
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion.cliente_id,
            proveedor_id=transaccion.proveedor_id,
            evento="pago_registrado",
            oferta_id=transaccion.orden_id,
        ))

        if background_tasks is not None:
            if transaccion.metodo_pago == MetodoPagoEnum.CONTRAENTREGA:
                event_bus.publish(NotificationDispatchEvent(
                    method="new_local_payment_to_provider_notify",
                    args=(
                        transaccion.proveedor_id,
                        transaccion.id,
                        f"{float(transaccion.monto_total):.2f}",
                    ),
                    background_tasks=background_tasks,
                ))
                # Confirmación al cliente mismo: la Entrega ya se creó en este
                # request, así que su propia tab "Recibe" ya tiene algo que
                # mostrar — sin esto, aceptar con pago local era la única
                # acción del cliente que nunca le generaba nada en su campana.
                event_bus.publish(NotificationDispatchEvent(
                    method="order_confirmed_to_client_notify",
                    args=(cliente_id, transaccion.id, transaccion.orden_id),
                    background_tasks=background_tasks,
                ))
            else:
                event_bus.publish(NotificationDispatchEvent(
                    method="new_payment_voucher_to_provider_notify",
                    args=(
                        transaccion.proveedor_id,
                        transaccion.id,
                        f"{float(transaccion.monto_total):.2f}",
                    ),
                    background_tasks=background_tasks,
                ))
                # Confirmación al cliente de que su comprobante quedó
                # enviado — todavía no hay Entrega (falta que el proveedor
                # valide), así que no toca su badge de "Recibe", solo su
                # campana e historial.
                event_bus.publish(NotificationDispatchEvent(
                    method="payment_submitted_to_client_notify",
                    args=(cliente_id, transaccion.id, transaccion.orden_id),
                    background_tasks=background_tasks,
                ))

        return transaccion

    # ── ACTUALIZAR DATOS (solo CLIENTE, PENDIENTE o reenvío tras CANCELADO) ──
    def update_by_client(
        self,
        db: Session,
        transaccion_id: int,
        data: TransaccionUpdateRequest,
        current_user: Usuario,
        cliente_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        require_role(
            current_user,
            RolUsuarioEnum.CLIENTE_FINAL,
            "Solo los clientes pueden actualizar sus transacciones",
        )

        transaccion = get_by_id(db, transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        if transaccion.cliente_id != cliente_id:
            raise BussinesException(
                detail="No autorizado para modificar esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )

        if transaccion.estado not in (
            EstadoTransaccionEnum.PENDIENTE,
            EstadoTransaccionEnum.CANCELADO,
        ):
            raise BussinesException(
                detail="Solo se pueden actualizar transacciones en estado PENDIENTE o CANCELADO",
                status_code=status.HTTP_409_CONFLICT,
            )

        # El estado de la transacción no alcanza: si la ventana de pago venció
        # entre el rechazo y el reenvío, la reserva se liberó y la oferta
        # volvió a estar disponible para otros. Sin esta validación el cliente
        # reactivaba un pago sobre un pedido que ya no era suyo.
        if transaccion.orden_id is not None:
            _validate_oferta_confirmada(db, transaccion.orden_id)

        # Reenvío tras anulación: CANCELADO es terminal salvo que el cliente
        # suba un comprobante nuevo, en cuyo caso la transacción vuelve a
        # PENDIENTE para que el proveedor la revise de nuevo. Sin comprobante
        # nuevo no tiene sentido "reactivar" un pago ya rechazado.
        reenviando = transaccion.estado == EstadoTransaccionEnum.CANCELADO
        if reenviando and data.contenido_base64 is None:
            raise BussinesException(
                detail="Adjunta un nuevo comprobante para reenviar el pago",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        if data.monto_total is not None:
            if transaccion.orden_id is not None:
                _validate_monto_matches_oferta(
                    db, transaccion.orden_id, data.monto_total
                )
            transaccion.monto_total = data.monto_total
        if data.fecha_pago is not None:
            transaccion.fecha_pago = data.fecha_pago

        if data.contenido_base64 is not None:
            # El ciclo anular -> resubir -> anular no puede ser infinito: al
            # agotar los intentos el caso pasa a la mesa de ayuda en vez de
            # dejar al cliente reintentando contra un negocio que no acepta.
            maximo = int(get_valor(db, "pago_intentos_max", 3))
            if (transaccion.intentos_comprobante or 0) >= maximo:
                transaccion.requiere_soporte = True
                update(db, transaccion)
                raise BussinesException(
                    detail=(
                        "Ya enviaste el máximo de comprobantes para este pedido. "
                        "Lo derivamos a soporte para resolverlo contigo."
                    ),
                    status_code=status.HTTP_409_CONFLICT,
                )
            transaccion.intentos_comprobante = (
                transaccion.intentos_comprobante or 0
            ) + 1
            transaccion.fecha_limite_validacion = _limite_validacion(db)

            imagen = get_imagen_by_transaccion_id(db, transaccion.id)
            if imagen:
                imagen.contenido, imagen.mime_type = desde_base64(
                    data.contenido_base64
                )
                update_imagen(db, imagen)
            else:
                nueva_imagen = ImagenTransferencia(
                    **campos_imagen(data.contenido_base64),
                    transaccion_id=transaccion.id,
                )
                save_imagen(db, nueva_imagen)

        if data.transferencia is not None:
            if data.transferencia.cuenta_destino_id is not None:
                _validate_cuentas(db, None, data.transferencia.cuenta_destino_id)

            transferencias = get_transferencias_by_transaccion_id(db, transaccion.id)
            if transferencias:
                t = transferencias[0]
                if data.transferencia.referencia is not None:
                    t.referencia = data.transferencia.referencia
                if data.transferencia.cuenta_destino_id is not None:
                    t.cuenta_destino_id = data.transferencia.cuenta_destino_id
                update_transferencia(db, t)

        if reenviando:
            transaccion.estado = EstadoTransaccionEnum.PENDIENTE

        transaccion = update(db, transaccion)

        if data.contenido_base64 is not None:
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=transaccion.cliente_id,
                proveedor_id=transaccion.proveedor_id,
                evento="pago_registrado",
                oferta_id=transaccion.orden_id,
            ))

        if data.contenido_base64 is not None and background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="new_payment_voucher_to_provider_notify",
                args=(
                    transaccion.proveedor_id,
                    transaccion.id,
                    f"{float(transaccion.monto_total):.2f}",
                ),
                background_tasks=background_tasks,
            ))

        transaccion_actualizada = get_by_id(db, transaccion.id)
        if transaccion_actualizada is None:
            raise BussinesException(
                detail="Error interno: la transacción no pudo recuperarse tras actualizarse",
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            )
        return transaccion_actualizada

    # ── VALIDAR (solo PROVEEDOR) ────────────────────────────────────────
    def validar(
        self,
        db: Session,
        transaccion_id: int,
        current_user: Usuario,
        proveedor_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        require_role(
            current_user,
            RolUsuarioEnum.PROVEEDOR,
            "Solo los proveedores pueden validar transacciones",
        )

        # Bloquea la fila: si otro operario del mismo negocio está
        # validando/anulando esta misma transacción a la vez, uno de los dos
        # espera acá y al obtener el lock ve el estado ya resuelto por el
        # otro, en vez de que ambos pasen el chequeo de PENDIENTE a la vez.
        transaccion = get_by_id_for_update(db, transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        if transaccion.proveedor_id != proveedor_id:
            raise BussinesException(
                detail="No autorizado para validar esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )

        if transaccion.estado != EstadoTransaccionEnum.PENDIENTE:
            raise BussinesException(
                detail="Solo se pueden validar transacciones en estado PENDIENTE",
                status_code=status.HTTP_409_CONFLICT,
            )

        try:
            transaccion = self._verificar_y_avanzar(db, transaccion)
            db.commit()
        except Exception:
            db.rollback()
            raise

        transaccion_validada = get_by_id(db, transaccion.id)
        if transaccion_validada is None:
            raise BussinesException(
                detail="Error interno: la transacción no pudo recuperarse tras validarse",
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            )
        transaccion = transaccion_validada

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion.cliente_id,
            proveedor_id=transaccion.proveedor_id,
            evento="pago_validado",
            oferta_id=transaccion.orden_id,
            estado_oferta=EstadoOfertaEnum.EN_PROCESO.value,
        ))

        if background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="transaction_validated_to_client_notify",
                args=(transaccion.cliente_id, transaccion.id, transaccion.orden_id),
                background_tasks=background_tasks,
            ))
        return transaccion

    # ── ANULAR (solo PROVEEDOR, foto no válida) ────────────────────────
    def anular(
        self,
        db: Session,
        transaccion_id: int,
        current_user: Usuario,
        proveedor_id: int,
        motivo: MotivoAnulacionEnum,
        nota: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        require_role(
            current_user,
            RolUsuarioEnum.PROVEEDOR,
            "Solo los proveedores pueden anular transacciones",
        )

        # Mismo lock que validar(): si dos operarios actúan a la vez sobre la
        # misma transacción (uno valida, otro anula), uno espera acá y ve el
        # resultado del otro al obtener el lock, en vez de pisarlo.
        transaccion = get_by_id_for_update(db, transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        if transaccion.proveedor_id != proveedor_id:
            raise BussinesException(
                detail="No autorizado para anular esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )

        # No solo CANCELADO: antes se permitía anular una transacción ya
        # VERIFICADO (con la Entrega ya creada por validar()), que es
        # exactamente la carrera que esto debe evitar -- anular() no revierte
        # nada de lo que validar() ya hizo, así que dejaría la Entrega viva
        # y el pago "anulado" al mismo tiempo. Solo se puede anular lo que
        # sigue pendiente de revisión.
        if transaccion.estado != EstadoTransaccionEnum.PENDIENTE:
            detail = (
                "La transacción ya está anulada"
                if transaccion.estado == EstadoTransaccionEnum.CANCELADO
                else "La transacción ya fue validada, no se puede anular"
            )
            raise BussinesException(
                detail=detail,
                status_code=status.HTTP_409_CONFLICT,
            )

        # "Otro" sin explicación no le sirve al cliente: no sabría qué corregir.
        if motivo == MotivoAnulacionEnum.OTRO and not (nota or "").strip():
            raise BussinesException(
                detail="Explica el motivo del rechazo para que el cliente sepa qué corregir",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        # Revisado: el reloj se apaga hasta que llegue un comprobante nuevo.
        transaccion.fecha_limite_validacion = None
        transaccion.motivo_anulacion = motivo
        transaccion.nota_anulacion = (nota or "").strip() or None

        if transaccion.orden_id is not None:
            # Vuelve a "confirmada, esperando pago" -- NO a RESERVADA, que
            # desde la confirmación manual significa "esperando al negocio":
            # el negocio ya confirmó, lo que falló fue el comprobante. Con
            # RESERVADA el pedido desaparecía de la pestaña Paga del cliente y
            # su reloj dejaba de correr.
            # El reloj arranca de cero: el original se consumió esperando esta
            # validación, no por demora del cliente.
            RequestService()._avanzar_estado_pedido(
                db, transaccion.orden_id, EstadoOfertaEnum.ACEPTADA
            )
            RequestService().reiniciar_ventana_pago(db, transaccion.orden_id)
        transaccion = anular(db, transaccion)

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion.cliente_id,
            proveedor_id=transaccion.proveedor_id,
            evento="pago_anulado",
            oferta_id=transaccion.orden_id,
            estado_oferta=EstadoOfertaEnum.ACEPTADA.value,
        ))

        if background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="transaction_rejected_to_client_notify",
                args=(
                    transaccion.cliente_id,
                    transaccion.id,
                    transaccion.orden_id,
                    _detalle_anulacion(motivo, transaccion.nota_anulacion),
                ),
                background_tasks=background_tasks,
            ))
        return transaccion

    def escalar_validaciones_vencidas(self, db: Session) -> int:
        """Deriva a soporte los comprobantes que el proveedor nunca revisó.

        No se cancelan solos: el cliente ya transfirió el dinero, y cerrar
        automáticamente lo dejaría pagado y sin pedido. Lo único seguro es
        que alguien lo mire.
        """
        ahora = datetime.now()

        vencidas = (
            db.query(Transaccion)
            .filter(
                Transaccion.estado == EstadoTransaccionEnum.PENDIENTE,
                Transaccion.requiere_soporte.is_(False),
                Transaccion.fecha_limite_validacion.isnot(None),
                Transaccion.fecha_limite_validacion <= ahora,
            )
            .all()
        )

        escaladas = []
        for transaccion in vencidas:
            try:
                transaccion.requiere_soporte = True
                db.commit()
                escaladas.append(transaccion.id)
            except Exception:
                db.rollback()
                logger.warning(
                    "escalar_validaciones_vencidas: falló la transacción %s",
                    transaccion.id,
                    exc_info=True,
                )

        if escaladas:
            logger.info("pagos_escalados_a_soporte count=%s", len(escaladas))
        return len(escaladas)

    def conceder_intento_extra(self, db: Session, transaccion_id: int) -> Transaccion:
        """Devuelve el caso a las partes con un intento más y el reloj de cero.

        Es la salida intermedia de la mesa de ayuda: evita que el límite sea
        una guillotina cuando el problema era una foto borrosa.
        """
        transaccion = get_by_id(db, transaccion_id)
        if transaccion is None:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        maximo = int(get_valor(db, "pago_intentos_max", 3))
        transaccion.intentos_comprobante = max(
            0, min(transaccion.intentos_comprobante or 0, maximo) - 1
        )
        transaccion.requiere_soporte = False
        transaccion.fecha_limite_validacion = _limite_validacion(db)
        transaccion = update(db, transaccion)

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion.cliente_id,
            proveedor_id=transaccion.proveedor_id,
            evento="intento_extra_concedido",
            oferta_id=transaccion.orden_id,
        ))
        return transaccion

    def liberar_pedido_por_soporte(
        self, db: Session, transaccion_id: int, resolucion: str
    ) -> Transaccion:
        """Da el pago por no realizado y devuelve el pedido al cliente.

        No registra obligación de devolución a propósito: si el pago nunca se
        acreditó, el dinero no salió de la cuenta del cliente. Si él sostiene
        que sí transfirió, eso se resuelve con su banco — la plataforma no
        tuvo el dinero en ningún momento.
        """
        transaccion = get_by_id(db, transaccion_id)
        if transaccion is None:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        transaccion.motivo_anulacion = MotivoAnulacionEnum.OTRO
        transaccion.nota_anulacion = resolucion.strip() or None
        transaccion.requiere_soporte = False
        transaccion.fecha_limite_validacion = None

        if transaccion.orden_id is not None:
            RequestService().liberar_reserva(db, transaccion.orden_id)
            RequestService()._avanzar_estado_pedido(
                db, transaccion.orden_id, EstadoOfertaEnum.ACTIVO
            )

        transaccion = anular(db, transaccion)

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion.cliente_id,
            proveedor_id=transaccion.proveedor_id,
            evento="pedido_liberado_por_soporte",
            oferta_id=transaccion.orden_id,
        ))
        return transaccion

    def cerrar_caso_soporte(self, db: Session, transaccion_id: int) -> Transaccion:
        """Saca el pago de la cola sin cambiar su estado.

        Se usa cuando soporte resolvió por fuera —el negocio reconoció el
        pago, o las partes se pusieron de acuerdo— y solo falta que el caso
        deje de aparecer.
        """
        transaccion = get_by_id(db, transaccion_id)
        if transaccion is None:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )
        transaccion.requiere_soporte = False
        # Sin limpiar el reloj vencido, el job de SLA vuelve a marcarla en la
        # siguiente pasada y el caso reaparece en la cola apenas se cierra.
        transaccion.fecha_limite_validacion = None
        return update(db, transaccion)

    # ── OBTENER POR ID ──────────────────────────────────────────────────
    def get_by_id(self, db: Session, transaccion_id: int) -> Transaccion:
        transaccion = get_by_id(db, transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )
        return transaccion

    def get_by_id_for_user(
        self,
        db: Session,
        transaccion_id: int,
        current_user: Usuario,
    ) -> Transaccion:
        transaccion = self.get_by_id(db, transaccion_id)
        if not self._is_transaccion_visible_for_user(
            db, transaccion, current_user
        ):
            raise BussinesException(
                detail="No autorizado para consultar esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )
        return transaccion

    def get_by_orden_for_user(
        self,
        db: Session,
        orden_id: int,
        current_user: Usuario,
    ) -> Transaccion:
        transaccion = get_by_orden_id(db, orden_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada para esta orden",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        if not self._is_transaccion_visible_for_user(
            db, transaccion, current_user
        ):
            raise BussinesException(
                detail="No autorizado para consultar esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )

        return transaccion

    # ── LISTAR POR CLIENTE (accesible por CLIENTE y PROVEEDOR) ──────────
    def get_by_cliente_id(self, db: Session, cliente_id: int) -> list[Transaccion]:
        return get_by_cliente_id(db, cliente_id)

    # ── LISTAR PAGINADO POR CLIENTE ──────────────────────────────────────
    def get_paginated_by_cliente(
        self,
        db: Session,
        cliente_id: int,
        page: int,
        limit: int,
        estado: EstadoTransaccionEnum | None,
        fecha_desde: date | None,
        fecha_hasta: date | None,
        proveedor_id: int | None = None,
    ) -> PaginatedTransaccionResponse:
        items, total = get_paginated_by_cliente_id(
            db,
            cliente_id,
            page,
            limit,
            estado,
            fecha_desde,
            fecha_hasta,
            proveedor_id,
        )
        # proveedor_id no-None significa que quien pide la lista es el
        # proveedor (ver get_paginated_by_cliente_for_user): oculta el
        # código de confirmación de entrega en ese caso.
        items_response = [TransaccionResponse.model_validate(t) for t in items]
        if proveedor_id is not None:
            items_response = [
                self._ocultar_codigo_entrega(r) for r in items_response
            ]
        return PaginatedTransaccionResponse(
            items=items_response,
            page=page,
            limit=limit,
            total=total,
            total_pages=math.ceil(total / limit) if limit else 0,
        )

    def get_paginated_by_cliente_for_user(
        self,
        db: Session,
        cliente_id: int,
        current_user: Usuario,
        page: int,
        limit: int,
        estado: EstadoTransaccionEnum | None,
        fecha_desde: date | None,
        fecha_hasta: date | None,
    ) -> PaginatedTransaccionResponse:
        active_roles = get_active_roles(current_user)

        if RolUsuarioEnum.CLIENTE_FINAL in active_roles:
            cliente = get_cliente_by_usuario_id(db, current_user.id)
            if cliente is not None and cliente.id == cliente_id:
                return self.get_paginated_by_cliente(
                    db=db,
                    cliente_id=cliente_id,
                    page=page,
                    limit=limit,
                    estado=estado,
                    fecha_desde=fecha_desde,
                    fecha_hasta=fecha_hasta,
                )

        if RolUsuarioEnum.PROVEEDOR in active_roles:
            proveedor = get_proveedor_by_usuario_id(db, current_user.id)
            if proveedor is not None:
                return self.get_paginated_by_cliente(
                    db=db,
                    cliente_id=cliente_id,
                    page=page,
                    limit=limit,
                    estado=estado,
                    fecha_desde=fecha_desde,
                    fecha_hasta=fecha_hasta,
                    proveedor_id=proveedor.id,
                )

        raise BussinesException(
            detail="No autorizado para ver transacciones",
            status_code=status.HTTP_403_FORBIDDEN,
        )

    # ── LISTAR PAGINADO POR PROVEEDOR ────────────────────────────────────
    def get_paginated_by_proveedor(
        self,
        db: Session,
        proveedor_id: int,
        page: int,
        limit: int,
        estado: EstadoTransaccionEnum | None,
        fecha_desde: date | None,
        fecha_hasta: date | None,
    ) -> PaginatedTransaccionResponse:
        items, total = get_paginated_by_proveedor_id(
            db, proveedor_id, page, limit, estado, fecha_desde, fecha_hasta
        )
        # Siempre es el proveedor pidiendo su propia lista de pagos: oculta
        # el código de confirmación de entrega.
        items_response = [
            self._ocultar_codigo_entrega(TransaccionResponse.model_validate(t))
            for t in items
        ]
        return PaginatedTransaccionResponse(
            items=items_response,
            page=page,
            limit=limit,
            total=total,
            total_pages=math.ceil(total / limit) if limit else 0,
        )


def get_transaccion_service() -> ITransaccionService:
    """Dependency provider de FastAPI: los routers piden `ITransaccionService`
    vía `Depends(get_transaccion_service)`, nunca instancian `TransaccionService`
    directamente."""
    return TransaccionService()
