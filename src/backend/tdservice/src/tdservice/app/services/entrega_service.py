import logging
import secrets
from datetime import datetime, timedelta
from decimal import Decimal
from math import ceil

from fastapi import BackgroundTasks, status
from sqlalchemy.orm import Session

from tdservice.app.core.events import (
    NotificationDispatchEvent,
    PedidoActualizadoEvent,
    event_bus,
)
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.core.permissions import get_active_roles
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import (
    ESTADOS_ENTREGA_ENTREGADA,
    ESTADOS_ENTREGA_REGISTRABLE,
    EstadoCustodiaEnum,
    EstadoDireccionEnum,
    EstadoEntregaEnum,
    EstadoOfertaEnum,
    EstadoTransaccionEnum,
    MetodoEntregaEnum,
    ResolucionDisputaEnum,
    RolUsuarioEnum,
    TipoEntregaOfertaEnum,
)
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.cliente_repository import get_cliente_by_usuario_id
from tdservice.app.repository.entrega_repository import (
    create as create_entrega,
)
from tdservice.app.repository.entrega_repository import (
    get_by_transaccion_id,
    get_paginated_delivery_list_by_cliente_id,
    get_paginated_delivery_list_by_proveedor_id,
)
from tdservice.app.repository.entrega_repository import (
    update as update_entrega,
)
from tdservice.app.repository.offer_repository import get_offer_by_id_for_entrega
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.repository.proveedor_repository import get_proveedor_by_usuario_id
from tdservice.app.repository.transaccion_repository import (
    get_by_id as get_transaccion_by_id,
)
from tdservice.app.repository.transaccion_repository import (
    get_by_id_for_update as get_transaccion_by_id_for_update,
)
from tdservice.app.schemas.response.entrega_destino_snapshot import (
    CoordenadasDestinoSnapshot,
    DireccionDestinoSnapshot,
    LocalProveedorDestinoSnapshot,
)
from tdservice.app.schemas.response.entrega_list import (
    CounterpartSummaryResponse,
    EntregaListDeliveryResponse,
    EntregaListItemResponse,
    EntregaListPaymentResponse,
    PaginatedEntregaListResponse,
)
from tdservice.app.services.interfaces.entrega_service import IEntregaService
from tdservice.app.services.notificacion_service import NotificacionService
from tdservice.app.services.request_service import RequestService
from tdservice.app.services.solicitud_direccion_entrega import (
    build_schema_from_proveedor_direccion,
    build_solicitud_direccion_entrega_schema,
)

logger = logging.getLogger(__name__)


class EntregaService(IEntregaService):
    def _generate_confirmation_code(self, ) -> str:
        return f"{secrets.randbelow(900000) + 100000}"

    def _pick_direccion_local(self, local: LocalProveedor | None) -> Direccion | None:
        if local is None or not local.direcciones:
            return None
        active = [d for d in local.direcciones if d.estado == EstadoDireccionEnum.ACTIVO]
        if not active:
            return None
        principal = next((d for d in active if d.es_principal), None)
        return principal or active[0]

    def _build_destino_snapshot_dict(self, oferta, metodo_entrega: MetodoEntregaEnum) -> dict:
        solicitud = oferta.solicitud
        if metodo_entrega == MetodoEntregaEnum.EN_LOCAL:
            loc = oferta.local
            dir_row = self._pick_direccion_local(loc)
            detail = (
                build_schema_from_proveedor_direccion(dir_row)
                if dir_row is not None
                else None
            )
            return LocalProveedorDestinoSnapshot(
                proveedor_id=oferta.proveedor_id,
                local_id=oferta.local_id,
                nombre_local=loc.nombre_local if loc else None,
                direccion=detail,
            ).model_dump(mode="json")

        # Coordenada y texto salen los dos del snapshot del pedido. Antes el
        # lat/lng venía del GPS del equipo y el texto de la dirección guardada,
        # así que el pin y la dirección podían apuntar a ciudades distintas
        # dentro de esta misma fila.
        structured = build_solicitud_direccion_entrega_schema(solicitud)
        lat = str(solicitud.latitud)
        lng = str(solicitud.longitud)
        titulo = solicitud.titulo or ""

        if structured is not None:
            return DireccionDestinoSnapshot(
                solicitud_id=solicitud.id,
                titulo=titulo,
                latitud=lat,
                longitud=lng,
                direccion=structured,
            ).model_dump(mode="json")

        return CoordenadasDestinoSnapshot(
            solicitud_id=solicitud.id,
            titulo=titulo,
            latitud=lat,
            longitud=lng,
        ).model_dump(mode="json")

    def _resolve_cliente_name(self, item) -> str:
        full_name = " ".join(
            part
            for part in [item.cliente_primer_nombre, item.cliente_apellido_paterno]
            if part
        ).strip()
        return full_name or item.cliente_codigo or "Cliente"

    def _resolve_proveedor_name(self, item) -> str:
        representative_name = " ".join(
            part
            for part in [
                item.proveedor_primer_nombre_representante,
                item.proveedor_apellido_paterno_representante,
            ]
            if part
        ).strip()
        return (
            item.proveedor_nombre_comercial
            or item.proveedor_razon_social
            or representative_name
            or item.proveedor_codigo
            or "Proveedor"
        )

    def _build_delivery_list_item(
        self,
        item, actor: str
    ) -> EntregaListItemResponse:
        if actor == "proveedor":
            counterpart = CounterpartSummaryResponse(
                id=item.cliente_id,
                tipo="CLIENTE",
                nombre=self._resolve_cliente_name(item),
            )
        else:
            counterpart = CounterpartSummaryResponse(
                id=item.proveedor_id,
                tipo="PROVEEDOR",
                nombre=self._resolve_proveedor_name(item),
            )

        return EntregaListItemResponse(
            entrega_id=item.entrega_id,
            transaccion_id=item.transaccion_id,
            orden_id=item.orden_id,
            titulo=item.solicitud_titulo or f"Entrega #{item.transaccion_id}",
            descripcion=item.solicitud_descripcion or "",
            solicitud_created_at=item.solicitud_created_at,
            counterpart=counterpart,
            payment=EntregaListPaymentResponse(
                estado=item.estado_transaccion.value,
                monto_total=float(item.monto_total),
                metodo_pago=item.metodo_pago.value,
            ),
            delivery=EntregaListDeliveryResponse(
                metodo_entrega=item.metodo_entrega.value,
                estado_entrega=item.estado_entrega.value,
                codigo_seguimiento=item.codigo_seguimiento,
                # El proveedor nunca debe ver el código de confirmación:
                # si lo viera podría marcar la entrega como completada sin
                # que el cliente se lo haya mostrado.
                codigo_confirmacion=(
                    None if actor == "proveedor" else item.codigo_confirmacion
                ),
            ),
            sort_at=item.sort_at,
            updated_at=item.updated_at,
        )

    def get_mis_entregas(
        self,
        db: Session,
        current_user: Usuario,
        actor: str,
        page: int,
        limit: int,
        estado_entrega: EstadoEntregaEnum | None = None,
        estado_transaccion: EstadoTransaccionEnum | None = None,
        solo_activas: bool = False,
    ) -> PaginatedEntregaListResponse:
        active_roles = get_active_roles(current_user)

        if actor == "proveedor":
            if RolUsuarioEnum.PROVEEDOR not in active_roles:
                raise BussinesException(
                    detail="No autorizado para consultar entregas como proveedor",
                    status_code=status.HTTP_403_FORBIDDEN,
                )
            proveedor = get_proveedor_by_usuario_id(db, current_user.id)
            if proveedor is None:
                raise BussinesException(
                    detail="Proveedor no encontrado para este usuario",
                    status_code=status.HTTP_404_NOT_FOUND,
                )
            rows, total = get_paginated_delivery_list_by_proveedor_id(
                db,
                proveedor.id,
                page,
                limit,
                estado_entrega=estado_entrega,
                estado_transaccion=estado_transaccion,
                solo_activas=solo_activas,
            )
        elif actor == "cliente":
            if RolUsuarioEnum.CLIENTE_FINAL not in active_roles:
                raise BussinesException(
                    detail="No autorizado para consultar entregas como cliente",
                    status_code=status.HTTP_403_FORBIDDEN,
                )
            cliente = get_cliente_by_usuario_id(db, current_user.id)
            if cliente is None:
                raise BussinesException(
                    detail="Cliente no encontrado para este usuario",
                    status_code=status.HTTP_404_NOT_FOUND,
                )
            rows, total = get_paginated_delivery_list_by_cliente_id(
                db,
                cliente.id,
                page,
                limit,
                estado_entrega=estado_entrega,
                estado_transaccion=estado_transaccion,
                solo_activas=solo_activas,
            )
        else:
            raise BussinesException(
                detail="Actor de entregas no soportado",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        return PaginatedEntregaListResponse(
            items=[
                self._build_delivery_list_item(item, actor)
                for item in rows
            ],
            page=page,
            limit=limit,
            total=total,
            total_pages=ceil(total / limit) if total > 0 else 0,
        )

    def create_for_transaccion(
        self,
        db: Session, transaccion: Transaccion, commit: bool = False
    ) -> Entrega | None:
        existing = get_by_transaccion_id(db, transaccion.id)
        if existing:
            if not transaccion.codigo_verificacion and existing.codigo_confirmacion:
                transaccion.codigo_verificacion = existing.codigo_confirmacion
            return existing

        if transaccion.orden_id is None:
            return None

        oferta = get_offer_by_id_for_entrega(db, transaccion.orden_id)
        if not oferta or oferta.tipo_entrega_seleccionado is None:
            return None

        metodo_entrega = (
            MetodoEntregaEnum.EN_LOCAL
            if oferta.tipo_entrega_seleccionado == TipoEntregaOfertaEnum.RETIRO_TIENDA
            else MetodoEntregaEnum.PROPIO
        )
        codigo_confirmacion = self._generate_confirmation_code()
        recargo = (
            Decimal(str(oferta.recargo_entrega_seleccionado))
            if oferta.recargo_entrega_seleccionado is not None
            else Decimal(0)
        )

        # "Pendiente de preparación" deja de ser un paso manual: la entrega
        # arranca directo en "En preparación" (implícito, sin acción del
        # proveedor) apenas se valida el pago. El único paso crítico que le
        # queda al proveedor es marcarla lista/en camino.
        entrega = Entrega(
            transaccion_id=transaccion.id,
            metodo_entrega=metodo_entrega,
            estado_entrega=EstadoEntregaEnum.EN_PREPARACION,
            costo_entrega=recargo,
            direccion_entrega=self._build_destino_snapshot_dict(
                oferta, metodo_entrega
            ),
            codigo_confirmacion=codigo_confirmacion,
            recordatorio_enviado=False,
            fecha_recordatorio_enviado=None,
            recordatorio_proveedor_enviado=False,
            fecha_recordatorio_proveedor_enviado=None,
            fecha_inicio_preparacion=datetime.now(),
        )
        transaccion.codigo_verificacion = codigo_confirmacion
        return create_entrega(db, entrega, commit=commit)

    def _get_owned_transaccion_for_provider(
        self,
        db: Session, transaccion_id: int, proveedor_id: int
    ) -> Transaccion:
        # Bloquea la fila: si dos operarios del mismo negocio transicionan la
        # misma entrega a la vez (uno "listo para retiro", otro "incidencia"),
        # uno espera y ve el resultado del otro al obtener el lock.
        transaccion = get_transaccion_by_id_for_update(db, transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )
        if transaccion.proveedor_id != proveedor_id:
            raise BussinesException(
                detail="No autorizado para gestionar esta entrega",
                status_code=status.HTTP_403_FORBIDDEN,
            )
        if transaccion.estado != EstadoTransaccionEnum.VERIFICADO:
            raise BussinesException(
                detail="La entrega solo puede gestionarse después de validar el pago",
                status_code=status.HTTP_409_CONFLICT,
            )
        if not transaccion.entrega:
            raise BussinesException(
                detail="La transacción aún no tiene una entrega asociada",
                status_code=status.HTTP_409_CONFLICT,
            )
        return transaccion

    def _get_owned_transaccion_for_client(
        self,
        db: Session, transaccion_id: int, cliente_id: int
    ) -> Transaccion:
        # Mismo motivo que en _get_owned_transaccion_for_provider: si dos
        # dispositivos de la misma cuenta de cliente confirman/reportan una
        # incidencia sobre la misma entrega a la vez, uno espera acá.
        transaccion = get_transaccion_by_id_for_update(db, transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )
        if transaccion.cliente_id != cliente_id:
            raise BussinesException(
                detail="No autorizado para confirmar esta entrega",
                status_code=status.HTTP_403_FORBIDDEN,
            )
        if not transaccion.entrega:
            raise BussinesException(
                detail="La transacción aún no tiene una entrega asociada",
                status_code=status.HTTP_409_CONFLICT,
            )
        return transaccion

    def _allowed_provider_transitions(
        self,
        metodo_entrega: MetodoEntregaEnum, current: EstadoEntregaEnum
    ) -> set[EstadoEntregaEnum]:
        if current == EstadoEntregaEnum.PENDIENTE_PREPARACION:
            return {EstadoEntregaEnum.EN_PREPARACION, EstadoEntregaEnum.CANCELADA}
        if current == EstadoEntregaEnum.EN_PREPARACION:
            if metodo_entrega == MetodoEntregaEnum.EN_LOCAL:
                return {
                    EstadoEntregaEnum.LISTO_PARA_RETIRO,
                    EstadoEntregaEnum.INCIDENCIA,
                    EstadoEntregaEnum.CANCELADA,
                }
            return {
                EstadoEntregaEnum.EN_CAMINO,
                EstadoEntregaEnum.INCIDENCIA,
                EstadoEntregaEnum.CANCELADA,
            }
        if current in {
            EstadoEntregaEnum.LISTO_PARA_RETIRO,
            EstadoEntregaEnum.EN_CAMINO,
        }:
            return {EstadoEntregaEnum.INCIDENCIA}
        if current == EstadoEntregaEnum.INCIDENCIA:
            if metodo_entrega == MetodoEntregaEnum.EN_LOCAL:
                return {
                    EstadoEntregaEnum.EN_PREPARACION,
                    EstadoEntregaEnum.LISTO_PARA_RETIRO,
                    EstadoEntregaEnum.CANCELADA,
                }
            return {
                EstadoEntregaEnum.EN_PREPARACION,
                EstadoEntregaEnum.EN_CAMINO,
                EstadoEntregaEnum.CANCELADA,
            }
        return set()

    def update_estado_by_transaccion(
        self,
        db: Session,
        transaccion_id: int,
        proveedor_id: int,
        nuevo_estado: EstadoEntregaEnum,
        codigo_seguimiento: str | None = None,
        observaciones: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        transaccion = self._get_owned_transaccion_for_provider(
            db, transaccion_id, proveedor_id
        )
        entrega = transaccion.entrega
        assert entrega is not None

        allowed = self._allowed_provider_transitions(
            entrega.metodo_entrega, entrega.estado_entrega
        )
        if nuevo_estado not in allowed:
            raise BussinesException(
                detail=(
                    "Transición de estado no permitida para esta entrega. "
                    f"Estado actual: {entrega.estado_entrega.value}"
                ),
                status_code=status.HTTP_409_CONFLICT,
            )

        now = datetime.now()
        entrega.estado_entrega = nuevo_estado

        if codigo_seguimiento is not None:
            entrega.codigo_seguimiento = codigo_seguimiento
        if observaciones is not None:
            entrega.observaciones = observaciones

        if nuevo_estado in {
            EstadoEntregaEnum.PENDIENTE_PREPARACION,
            EstadoEntregaEnum.EN_PREPARACION,
        }:
            entrega.recordatorio_proveedor_enviado = False
            entrega.fecha_recordatorio_proveedor_enviado = None

        if nuevo_estado in {
            EstadoEntregaEnum.LISTO_PARA_RETIRO,
            EstadoEntregaEnum.EN_CAMINO,
        }:
            entrega.recordatorio_enviado = False
            entrega.fecha_recordatorio_enviado = None

        if nuevo_estado == EstadoEntregaEnum.EN_PREPARACION:
            entrega.fecha_inicio_preparacion = now
        elif nuevo_estado == EstadoEntregaEnum.PENDIENTE_PREPARACION:
            entrega.fecha_inicio_preparacion = None

        if nuevo_estado == EstadoEntregaEnum.LISTO_PARA_RETIRO:
            entrega.fecha_lista = now
        elif nuevo_estado == EstadoEntregaEnum.EN_CAMINO:
            entrega.fecha_despacho = now

        if nuevo_estado == EstadoEntregaEnum.CANCELADA:
            # El proveedor cancela DESPUÉS de que el cliente ya pagó -- sin
            # esto la Oferta/Solicitud quedaban pegadas en EN_PROCESO/ACEPTADA
            # para siempre (ni republicar_solicitud ni un nuevo proveedor las
            # alcanzan), la custodia nunca se liberaba/reembolsaba, y el
            # cliente no tenía ningún camino de reclamo porque CANCELADA no
            # habilita abrir_disputa. Mismo tratamiento que resolver_disputa
            # cuando falla a favor del cliente: el proveedor canceló, no el
            # cliente, así que el dinero es del cliente.
            reembolsa_plataforma = self._reembolsar_custodia(transaccion)
            entrega.requiere_reembolso = not reembolsa_plataforma

        update_entrega(db, entrega, commit=False)

        if nuevo_estado == EstadoEntregaEnum.CANCELADA and transaccion.orden_id is not None:
            RequestService()._avanzar_estado_pedido(
                db, transaccion.orden_id, EstadoOfertaEnum.CANCELADA
            )

        db.commit()
        transaccion_actualizada = get_transaccion_by_id(db, transaccion.id)

        if (
            nuevo_estado == EstadoEntregaEnum.CANCELADA
            and transaccion_actualizada.orden_id is not None
        ):
            NotificacionService().marcar_finalizadas_por_oferta(
                transaccion_actualizada.orden_id
            )

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion_actualizada.cliente_id,
            proveedor_id=transaccion_actualizada.proveedor_id,
            evento="entrega_estado_cambiado",
            oferta_id=transaccion_actualizada.orden_id,
        ))

        if background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="delivery_status_updated_to_client_notify",
                args=(
                    transaccion_actualizada.cliente_id,
                    transaccion_actualizada.id,
                    transaccion_actualizada.orden_id,
                    nuevo_estado,
                ),
                background_tasks=background_tasks,
            ))
        return transaccion_actualizada

    def confirmar_by_transaccion(
        self,
        db: Session,
        transaccion_id: int,
        cliente_id: int,
        codigo_confirmacion: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        transaccion = self._get_owned_transaccion_for_client(
            db, transaccion_id, cliente_id
        )
        if transaccion.estado != EstadoTransaccionEnum.VERIFICADO:
            raise BussinesException(
                detail="La entrega solo puede confirmarse después de validar el pago",
                status_code=status.HTTP_409_CONFLICT,
            )

        entrega = transaccion.entrega
        assert entrega is not None
        # Incluye ENTREGADA: si el proveedor ya la registró, el cliente puede
        # dar el visto bueno sin esperar a que venza la ventana.
        confirmables = ESTADOS_ENTREGA_REGISTRABLE | {EstadoEntregaEnum.ENTREGADA}
        if entrega.estado_entrega not in confirmables:
            raise BussinesException(
                detail="La entrega aún no está lista para ser confirmada",
                status_code=status.HTTP_409_CONFLICT,
            )

        if (
            codigo_confirmacion
            and entrega.codigo_confirmacion
            and codigo_confirmacion != entrega.codigo_confirmacion
        ):
            raise BussinesException(
                detail="El código de confirmación no es válido",
                status_code=status.HTTP_409_CONFLICT,
            )

        now = datetime.now()
        entrega.estado_entrega = EstadoEntregaEnum.COMPLETADA
        entrega.fecha_entrega = now
        transaccion.fecha_entrega = now
        self._liberar_custodia(transaccion)
        update_entrega(db, entrega, commit=False)
        if transaccion.orden_id is not None:
            RequestService()._avanzar_estado_pedido(
                db, transaccion.orden_id, EstadoOfertaEnum.COMPLETADA
            )
        db.flush()
        db.commit()
        transaccion_actualizada = get_transaccion_by_id(db, transaccion.id)
        if transaccion.orden_id is not None:
            if background_tasks is not None:
                background_tasks.add_task(
                    NotificacionService().marcar_finalizadas_por_oferta,
                    transaccion.orden_id,
                )
            else:
                NotificacionService().marcar_finalizadas_por_oferta(transaccion.orden_id)
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion_actualizada.cliente_id,
            proveedor_id=transaccion_actualizada.proveedor_id,
            evento="entrega_confirmada",
            oferta_id=transaccion_actualizada.orden_id,
        ))

        if background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="delivery_confirmed_to_provider_notify",
                args=(
                    transaccion_actualizada.proveedor_id,
                    transaccion_actualizada.id,
                    transaccion_actualizada.orden_id,
                    transaccion_actualizada.cliente_id,
                ),
                background_tasks=background_tasks,
            ))
        return transaccion_actualizada

    # ── Entrega con prueba ──────────────────────────────────────────────

    _VENTANA_DISPUTA_DEFECTO_HORAS = 48
    _VENTANA_SIN_PRUEBA_DEFECTO_HORAS = 96

    def registrar_entrega_por_proveedor(
        self,
        db: Session,
        transaccion_id: int,
        proveedor_id: int,
        codigo_confirmacion: str | None = None,
        observaciones: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        """El proveedor cierra la entrega con el código que le muestra el cliente.

        Mueve el cierre a quien tiene motivo para cerrar —su venta completada—
        y exige que el cliente haya estado presente para dictarle el código.

        Sin código se acepta el registro, pero como declaración y no como
        prueba: esas entregas no se cierran solas.
        """
        transaccion = self._get_owned_transaccion_for_provider(
            db, transaccion_id, proveedor_id
        )
        entrega = transaccion.entrega
        assert entrega is not None

        if entrega.estado_entrega not in ESTADOS_ENTREGA_REGISTRABLE:
            raise BussinesException(
                detail=(
                    "La entrega debe estar lista para retiro o en camino para "
                    "poder registrarse"
                ),
                status_code=status.HTTP_409_CONFLICT,
            )

        codigo = (codigo_confirmacion or "").strip()
        con_prueba = bool(codigo)

        if con_prueba:
            if not entrega.codigo_confirmacion:
                raise BussinesException(
                    detail="Esta entrega no tiene código de confirmación asignado",
                    status_code=status.HTTP_409_CONFLICT,
                )
            if codigo != entrega.codigo_confirmacion:
                raise BussinesException(
                    detail="El código no coincide. Pídele al cliente que te lo muestre de nuevo.",
                    status_code=status.HTTP_409_CONFLICT,
                )
        elif not (observaciones or "").strip():
            # Sin código y sin explicación no queda constancia de nada.
            raise BussinesException(
                detail=(
                    "Ingresa el código del cliente o explica por qué no pudiste "
                    "obtenerlo"
                ),
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        now = datetime.now()
        horas = int(
            get_valor(
                db,
                "entrega_ventana_disputa_horas" if con_prueba
                else "entrega_ventana_sin_prueba_horas",
                self._VENTANA_DISPUTA_DEFECTO_HORAS if con_prueba
                else self._VENTANA_SIN_PRUEBA_DEFECTO_HORAS,
            )
        )

        entrega.estado_entrega = EstadoEntregaEnum.ENTREGADA
        entrega.confirmada_con_codigo = con_prueba
        entrega.fecha_entrega = now
        entrega.fecha_cierre_ventana = now + timedelta(hours=horas)
        if observaciones:
            entrega.observaciones = observaciones
        transaccion.fecha_entrega = now

        update_entrega(db, entrega, commit=False)
        db.commit()

        transaccion_actualizada = get_transaccion_by_id(db, transaccion.id)
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion_actualizada.cliente_id,
            proveedor_id=transaccion_actualizada.proveedor_id,
            evento="entrega_registrada",
            oferta_id=transaccion_actualizada.orden_id,
        ))
        event_bus.publish(NotificationDispatchEvent(
            method="delivery_registered_to_client_notify",
            args=(
                transaccion_actualizada.cliente_id,
                transaccion_actualizada.id,
                transaccion_actualizada.orden_id,
                con_prueba,
            ),
            needs_background_tasks=False,
        ))
        return transaccion_actualizada

    def abrir_disputa(
        self,
        db: Session,
        transaccion_id: int,
        cliente_id: int,
        motivo: str,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion:
        """El cliente reclama sobre una entrega registrada.

        Congela el cierre automático: mientras haya reclamo, el pedido no se
        cierra solo por el paso del tiempo.
        """
        transaccion = self._get_owned_transaccion_for_client(
            db, transaccion_id, cliente_id
        )
        entrega = transaccion.entrega
        assert entrega is not None

        if entrega.estado_entrega not in ESTADOS_ENTREGA_ENTREGADA:
            raise BussinesException(
                detail="Solo se puede reclamar sobre una entrega ya registrada",
                status_code=status.HTTP_409_CONFLICT,
            )
        if not (motivo or "").strip():
            raise BussinesException(
                detail="Cuéntanos qué pasó con tu pedido",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        entrega.estado_entrega = EstadoEntregaEnum.EN_DISPUTA
        entrega.motivo_disputa = motivo.strip()
        entrega.fecha_cierre_ventana = None
        update_entrega(db, entrega, commit=False)
        db.commit()

        transaccion_actualizada = get_transaccion_by_id(db, transaccion.id)
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion_actualizada.cliente_id,
            proveedor_id=transaccion_actualizada.proveedor_id,
            evento="disputa_abierta",
            oferta_id=transaccion_actualizada.orden_id,
        ))
        event_bus.publish(NotificationDispatchEvent(
            method="dispute_opened_to_provider_notify",
            args=(
                transaccion_actualizada.proveedor_id,
                transaccion_actualizada.id,
                transaccion_actualizada.orden_id,
            ),
            needs_background_tasks=False,
        ))
        return transaccion_actualizada

    def cerrar_entregas_vencidas(self, db: Session) -> int:
        """Cierra las entregas probadas cuya ventana de disputa venció.

        Solo alcanza a las que tienen prueba: una entrega declarada sin código
        no se cierra sola, porque nadie confirmó del otro lado.
        """
        ahora = datetime.now()

        vencidas_ids = [
            row[0]
            for row in db.query(Entrega.id)
            .filter(
                Entrega.estado_entrega == EstadoEntregaEnum.ENTREGADA,
                Entrega.confirmada_con_codigo.is_(True),
                Entrega.fecha_cierre_ventana.isnot(None),
                Entrega.fecha_cierre_ventana <= ahora,
            )
            .all()
        ]

        cerradas = []
        for entrega_id in vencidas_ids:
            try:
                # FOR UPDATE + re-chequeo: entre el SELECT de arriba y este
                # punto el cliente pudo abrir una disputa (abrir_disputa)
                # sobre esta misma entrega. Sin re-leer su estado actual
                # acá, este job pisaba silenciosamente ese cambio con un
                # UPDATE ciego basado en el objeto cargado al inicio del
                # batch -- perdiendo el reclamo y liberando la custodia al
                # proveedor pese al reclamo activo.
                entrega = (
                    db.query(Entrega)
                    .filter(Entrega.id == entrega_id)
                    .with_for_update()
                    .first()
                )
                if (
                    entrega is None
                    or entrega.estado_entrega != EstadoEntregaEnum.ENTREGADA
                    or not entrega.confirmada_con_codigo
                    or entrega.fecha_cierre_ventana is None
                    or entrega.fecha_cierre_ventana > datetime.now()
                ):
                    db.rollback()
                    continue

                entrega.estado_entrega = EstadoEntregaEnum.COMPLETADA
                entrega.fecha_cierre_ventana = None
                transaccion = entrega.transaccion
                if transaccion is not None:
                    self._liberar_custodia(transaccion)
                if transaccion is not None and transaccion.orden_id is not None:
                    RequestService()._avanzar_estado_pedido(
                        db, transaccion.orden_id, EstadoOfertaEnum.COMPLETADA
                    )
                db.commit()
                if transaccion is not None:
                    cerradas.append(
                        (transaccion.id, transaccion.orden_id, transaccion.cliente_id,
                         transaccion.proveedor_id)
                    )
            except Exception:
                db.rollback()
                logger.warning(
                    "cerrar_entregas_vencidas: no se pudo cerrar la entrega %s",
                    entrega_id,
                    exc_info=True,
                )

        for transaccion_id, orden_id, cliente_id, proveedor_id in cerradas:
            if orden_id is not None:
                NotificacionService().marcar_finalizadas_por_oferta(orden_id)
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=cliente_id,
                proveedor_id=proveedor_id,
                evento="pedido_cerrado",
                oferta_id=orden_id,
            ))
            event_bus.publish(NotificationDispatchEvent(
                method="order_auto_closed_notify",
                args=(cliente_id, proveedor_id, transaccion_id, orden_id),
                needs_background_tasks=False,
            ))

        return len(cerradas)



    # ── Custodia ────────────────────────────────────────────────────────
    # El dinero se mueve con el desenlace del pedido: se libera al proveedor
    # cuando la entrega se cierra bien, y se devuelve al cliente cuando el
    # reclamo se resuelve a su favor. Si nunca hubo custodia no hay nada que
    # mover — el pago fue directo entre las partes.

    @staticmethod
    def _liberar_custodia(transaccion: Transaccion) -> None:
        if transaccion.estado_custodia == EstadoCustodiaEnum.RETENIDO:
            transaccion.estado_custodia = EstadoCustodiaEnum.LIBERADO
            transaccion.fecha_liberacion_custodia = datetime.now()

    @staticmethod
    def _reembolsar_custodia(transaccion: Transaccion) -> bool:
        """Devuelve True si la plataforma se hace cargo del reembolso.

        Con el dinero retenido lo devuelve ella; sin custodia solo puede
        registrar que el proveedor debe hacerlo.
        """
        if transaccion.estado_custodia == EstadoCustodiaEnum.RETENIDO:
            transaccion.estado_custodia = EstadoCustodiaEnum.REEMBOLSADO
            transaccion.fecha_reembolso_custodia = datetime.now()
            return True
        return False

    def retirar_disputa(
        self, db: Session, transaccion_id: int, cliente_id: int
    ) -> Transaccion:
        """El cliente da por resuelto su propio reclamo.

        La ventana arranca de nuevo completa: el tiempo se consumió esperando
        una respuesta, no por inacción suya.
        """
        transaccion = self._get_owned_transaccion_for_client(
            db, transaccion_id, cliente_id
        )
        entrega = transaccion.entrega
        assert entrega is not None

        if entrega.estado_entrega != EstadoEntregaEnum.EN_DISPUTA:
            raise BussinesException(
                detail="Este pedido no tiene un reclamo abierto",
                status_code=status.HTTP_409_CONFLICT,
            )

        horas = int(
            get_valor(
                db,
                "entrega_ventana_disputa_horas" if entrega.confirmada_con_codigo
                else "entrega_ventana_sin_prueba_horas",
                self._VENTANA_DISPUTA_DEFECTO_HORAS if entrega.confirmada_con_codigo
                else self._VENTANA_SIN_PRUEBA_DEFECTO_HORAS,
            )
        )
        entrega.estado_entrega = EstadoEntregaEnum.ENTREGADA
        entrega.motivo_disputa = None
        entrega.fecha_cierre_ventana = datetime.now() + timedelta(hours=horas)
        update_entrega(db, entrega, commit=False)
        db.commit()

        transaccion_actualizada = get_transaccion_by_id(db, transaccion.id)
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion_actualizada.cliente_id,
            proveedor_id=transaccion_actualizada.proveedor_id,
            evento="disputa_retirada",
            oferta_id=transaccion_actualizada.orden_id,
        ))
        return transaccion_actualizada

    def resolver_disputa(
        self,
        db: Session,
        transaccion_id: int,
        usuario_id: int,
        a_favor: ResolucionDisputaEnum,
        resolucion: str,
    ) -> Transaccion:
        """Soporte arbitra un reclamo abierto.

        A favor del proveedor el pedido se cierra normal. A favor del cliente
        la entrega queda cancelada y se **registra** la obligación de
        reembolso: sin custodia del dinero, la plataforma no puede devolverlo
        por su cuenta, así que lo deja anotado y visible en vez de fingir que
        lo resolvió.

        Bloquea la fila (FOR UPDATE), a diferencia de antes: si el cliente
        retira su reclamo (retirar_disputa, que sí lockea) justo mientras
        soporte está resolviendo con datos ya leídos, un UPDATE ciego acá
        pisaba la retirada -- cancelando/completando una entrega que el
        cliente ya había dado por resuelta, y en el caso "a favor del
        cliente" dejando una obligación de reembolso sobre un reclamo que ya
        no existía.
        """
        transaccion = get_transaccion_by_id_for_update(db, transaccion_id)
        if transaccion is None or transaccion.entrega is None:
            raise BussinesException(
                detail="Transacción o entrega no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        entrega = transaccion.entrega
        if entrega.estado_entrega != EstadoEntregaEnum.EN_DISPUTA:
            raise BussinesException(
                detail="Este pedido no tiene un reclamo abierto",
                status_code=status.HTTP_409_CONFLICT,
            )
        if not (resolucion or "").strip():
            raise BussinesException(
                detail="Registra en qué quedó el reclamo",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        a_favor_cliente = a_favor == ResolucionDisputaEnum.CLIENTE

        entrega.estado_entrega = (
            EstadoEntregaEnum.CANCELADA if a_favor_cliente
            else EstadoEntregaEnum.COMPLETADA
        )
        entrega.disputa_a_favor = a_favor
        entrega.resolucion_disputa = resolucion.strip()
        entrega.fecha_resolucion_disputa = datetime.now()
        entrega.resuelta_por_usuario_id = usuario_id
        # Con custodia devuelve la plataforma; sin custodia solo se puede
        # dejar registrado que el proveedor debe hacerlo.
        reembolsa_plataforma = (
            self._reembolsar_custodia(transaccion) if a_favor_cliente else False
        )
        if not a_favor_cliente:
            self._liberar_custodia(transaccion)
        entrega.requiere_reembolso = a_favor_cliente and not reembolsa_plataforma
        entrega.fecha_cierre_ventana = None
        update_entrega(db, entrega, commit=False)

        if transaccion.orden_id is not None:
            RequestService()._avanzar_estado_pedido(
                db,
                transaccion.orden_id,
                EstadoOfertaEnum.CANCELADA if a_favor_cliente
                else EstadoOfertaEnum.COMPLETADA,
            )
        db.commit()

        transaccion_actualizada = get_transaccion_by_id(db, transaccion.id)
        if transaccion_actualizada.orden_id is not None:
            NotificacionService().marcar_finalizadas_por_oferta(
                transaccion_actualizada.orden_id
            )
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=transaccion_actualizada.cliente_id,
            proveedor_id=transaccion_actualizada.proveedor_id,
            evento="disputa_resuelta",
            oferta_id=transaccion_actualizada.orden_id,
        ))
        event_bus.publish(NotificationDispatchEvent(
            method="dispute_resolved_notify",
            args=(
                transaccion_actualizada.cliente_id,
                transaccion_actualizada.proveedor_id,
                transaccion_actualizada.id,
                transaccion_actualizada.orden_id,
                a_favor_cliente,
            ),
            needs_background_tasks=False,
        ))
        return transaccion_actualizada

    def escalar_entregas_sin_confirmar(self, db: Session) -> int:
        """Las entregas declaradas sin código que el cliente nunca confirmó.

        No se cierran solas —nadie probó nada— pero tampoco pueden quedarse
        abiertas para siempre: vencida la ventana pasan a reclamo para que
        soporte las resuelva. Siempre terminan en un estado accionable.
        """
        ahora = datetime.now()

        vencidas_ids = [
            row[0]
            for row in db.query(Entrega.id)
            .filter(
                Entrega.estado_entrega == EstadoEntregaEnum.ENTREGADA,
                Entrega.confirmada_con_codigo.is_(False),
                Entrega.fecha_cierre_ventana.isnot(None),
                Entrega.fecha_cierre_ventana <= ahora,
            )
            .all()
        ]

        escaladas = []
        for entrega_id in vencidas_ids:
            try:
                # Mismo motivo que en cerrar_entregas_vencidas: re-chequear
                # bajo lock antes de escribir, no confiar en el objeto
                # cargado en el SELECT batch de arriba.
                entrega = (
                    db.query(Entrega)
                    .filter(Entrega.id == entrega_id)
                    .with_for_update()
                    .first()
                )
                if (
                    entrega is None
                    or entrega.estado_entrega != EstadoEntregaEnum.ENTREGADA
                    or entrega.confirmada_con_codigo
                    or entrega.fecha_cierre_ventana is None
                    or entrega.fecha_cierre_ventana > datetime.now()
                ):
                    db.rollback()
                    continue

                entrega.estado_entrega = EstadoEntregaEnum.EN_DISPUTA
                entrega.motivo_disputa = (
                    "El pedido se registró como entregado sin código y el "
                    "cliente no confirmó la recepción dentro del plazo."
                )
                entrega.fecha_cierre_ventana = None
                db.commit()
                transaccion = entrega.transaccion
                if transaccion is not None:
                    escaladas.append(
                        (transaccion.id, transaccion.orden_id,
                         transaccion.cliente_id, transaccion.proveedor_id)
                    )
            except Exception:
                db.rollback()
                logger.warning(
                    "escalar_entregas_sin_confirmar: falló la entrega %s",
                    entrega_id,
                    exc_info=True,
                )

        for transaccion_id, orden_id, cliente_id, proveedor_id in escaladas:
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=cliente_id,
                proveedor_id=proveedor_id,
                evento="entrega_escalada",
                oferta_id=orden_id,
            ))
            event_bus.publish(NotificationDispatchEvent(
                method="dispute_opened_to_provider_notify",
                args=(proveedor_id, transaccion_id, orden_id),
                needs_background_tasks=False,
            ))
            # El cliente es quien más necesita enterarse acá -- es su propia
            # inacción la que mandó el pedido a revisión de soporte, y antes
            # no se le avisaba nada (cliente_id=None en el evento de arriba,
            # sin ninguna notificación dirigida a él). Reusa el tipo
            # DELIVERY_STATUS_UPDATED existente en vez de sumar un enum
            # nuevo (con su migración de BD) solo para este caso.
            if cliente_id is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="_task_delivery_status_updated_to_client",
                    args=(
                        cliente_id,
                        transaccion_id,
                        orden_id,
                        "Se envió a revisión de soporte porque no confirmaste "
                        "la recepción a tiempo.",
                        EstadoEntregaEnum.EN_DISPUTA.value,
                    ),
                    needs_background_tasks=False,
                ))

        return len(escaladas)

def get_entrega_service() -> IEntregaService:
    return EntregaService()
