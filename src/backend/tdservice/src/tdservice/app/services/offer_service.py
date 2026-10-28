import logging
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime
from decimal import Decimal
from math import ceil
from typing import TYPE_CHECKING

logger = logging.getLogger(__name__)
logger.setLevel(logging.INFO)

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.database import SessionLocal
from tdservice.app.core.events import (
    NotificationDispatchEvent,
    PedidoActualizadoEvent,
    event_bus,
)
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.enums import (
    ESTADOS_OFERTA_BLOQUEAN_NUEVA,
    ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD,
    EstadoDireccionEnum,
    EstadoOfertaEnum,
    EstadoSolicitudEnum,
    NivelRegistroClienteEnum,
    TipoEntregaOfertaEnum,
)
from tdservice.app.models.ImagenOferta import ImagenOferta
from tdservice.app.models.Oferta import DetalleOferta, Oferta
from tdservice.app.models.ProformaOferta import ProformaOferta
from tdservice.app.repository.calificacion_repository import (
    get_cumplimiento_by_proveedores,
    get_promedios_by_evaluados,
)
from tdservice.app.repository.offer_detail_repository import create_offer_detail
from tdservice.app.repository.offer_repository import (
    create_offer,
    get_offer_by_id,
    get_offers_by_proveedor_id,
    get_offers_by_solicitud_id,
    update_offer,
)
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.repository.proveedor_cercania_repository import (
    coordenadas_de_locales,
    proveedor_alcanza,
)
from tdservice.app.schemas.request.oferta import (
    OfertaCreateRequest,
    OfertaUpdateRequest,
)
from tdservice.app.schemas.response.detalle_oferta import DetalleOfertaSchema
from tdservice.app.schemas.response.oferta import (
    DistanciaEstimadaSchema,
    LocalInfoSchema,
    ModalidadEntregaEnum,
    OfertaEntregaSchema,
    OfertaEnvioSchema,
    OfertaListSchema,
    OfertaLogisticaSchema,
    OfertaOrdenadaSchema,
    OfertaSchema,
    OfertasOrdenadasPaginadasResponse,
    OfertasOrdenadasResponse,
    OfferReadinessSchema,
    OrdenOfertasEnum,
    PaginatedOffersResponse,
    ProveedorInfoSchema,
)
from tdservice.app.services.interfaces.offer_service import IOfferService
from tdservice.app.utils.distance import calculate_haversine_distance
from tdservice.app.utils.documento_policy import pdf_desde_base64
from tdservice.app.utils.imagen_policy import construir_imagenes, validar_cantidad
from tdservice.app.utils.local_info import (
    build_address_summary as _shared_build_address_summary,
)
from tdservice.app.utils.local_info import (
    get_active_local_address as _shared_get_active_local_address,
)
from tdservice.app.utils.maps_client import get_road_distance_km
from tdservice.app.utils.money import money

if TYPE_CHECKING:
    from tdservice.app.models.Solicitud import Solicitud


class OfferService(IOfferService):
    @staticmethod
    def _validar_cantidad_fotos(db: Session, fotos: list[str]) -> None:
        validar_cantidad(
            fotos, int(get_valor(db, "oferta_imagenes_max", 5)), "a una oferta"
        )

    @staticmethod
    def _reemplazar_imagenes(db: Session, oferta: Oferta, fotos: list[str]) -> None:
        """Deja la oferta exactamente con las fotos recibidas, en ese orden.

        La portada se suelta antes de tocar la colección: `ofertas.imagen_id`
        apunta a una de las filas que están por borrarse.
        """
        oferta.imagen_id = None
        db.flush()

        oferta.imagenes = construir_imagenes(
            ImagenOferta, fotos, oferta_id=oferta.id
        )
        db.flush()

        oferta.imagen_id = oferta.imagenes[0].id if oferta.imagenes else None

    @staticmethod
    def _reemplazar_proforma(
        db: Session,
        oferta: Oferta,
        proforma_pdf_base64: str | None,
        nombre_archivo: str | None,
    ) -> None:
        """Deja la oferta con la proforma recibida, o sin ninguna si viene
        vacía. Simétrico a `_reemplazar_imagenes`: siempre se llama, nunca
        solo cuando hay contenido nuevo, para que borrar también pase por
        acá."""
        if oferta.proforma is not None:
            db.delete(oferta.proforma)
            db.flush()

        if not proforma_pdf_base64:
            return

        contenido = pdf_desde_base64(proforma_pdf_base64)
        oferta.proforma = ProformaOferta(
            oferta_id=oferta.id,
            contenido_pdf=contenido,
            mime_type="application/pdf",
            nombre_archivo=nombre_archivo or "proforma.pdf",
            tamano_bytes=len(contenido),
        )

    """
    Servicio para la gestión del ciclo de vida de las ofertas.
    """

    _money = staticmethod(money)

    def _validate_detail_totals(
        self,
        subtotal_productos: Decimal,
        detalles,
    ) -> None:
        if not detalles:
            return

        subtotal_detalles = sum(
            (self._money(detalle.subtotal_linea) for detalle in detalles),
            Decimal(0),
        )
        if self._money(subtotal_productos) != self._money(
            subtotal_detalles
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La suma de los subtotales de los detalles no coincide con subtotal_productos",
            )

    def _delivery_available(
        self,
        oferta: Oferta, tipo_entrega: TipoEntregaOfertaEnum
    ) -> bool:
        if tipo_entrega == TipoEntregaOfertaEnum.RETIRO_TIENDA:
            return bool(oferta.ofrece_retiro_tienda)
        return bool(oferta.ofrece_envio_domicilio)

    def _minimum_total(self, oferta: Oferta) -> Decimal:
        subtotal = self._money(oferta.total)
        totals: list[Decimal] = []

        if oferta.ofrece_retiro_tienda:
            totals.append(subtotal)

        if oferta.ofrece_envio_domicilio:
            totals.append(
                subtotal + self._money(oferta.costo_envio_domicilio)
            )

        if not totals:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La oferta debe tener al menos una modalidad de entrega",
            )

        return min(totals)

    def _minimum_tiempo(self, oferta: Oferta) -> int | None:
        """Menor tiempo estimado entre las modalidades que la oferta ofrece.

        A diferencia de `_minimum_total`, acá el tiempo sin cargar es
        `None` (no 0): un 0 se leería como "instantáneo" y la pondría
        primera en orden de rapidez, cuando en realidad el proveedor
        nunca lo estimó.
        """
        tiempos: list[int] = []

        if oferta.ofrece_retiro_tienda and oferta.tiempo_retiro_tienda_minutos:
            tiempos.append(oferta.tiempo_retiro_tienda_minutos)

        if oferta.ofrece_envio_domicilio and oferta.tiempo_envio_domicilio_minutos:
            tiempos.append(oferta.tiempo_envio_domicilio_minutos)

        return min(tiempos) if tiempos else None

    def _apply_selected_delivery_snapshot(self, oferta: Oferta) -> None:
        if oferta.tipo_entrega_seleccionado is None:
            return

        if oferta.tipo_entrega_seleccionado == TipoEntregaOfertaEnum.RETIRO_TIENDA:
            if not oferta.ofrece_retiro_tienda:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La oferta no ofrece retiro en tienda",
                )
            recargo = Decimal(0)
            tiempo = oferta.tiempo_retiro_tienda_minutos
        else:
            if not oferta.ofrece_envio_domicilio:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La oferta no ofrece envío a domicilio",
                )
            recargo = oferta.costo_envio_domicilio
            if recargo is None or oferta.tiempo_envio_domicilio_minutos is None:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La oferta no tiene configurado el envío a domicilio",
                )
            tiempo = oferta.tiempo_envio_domicilio_minutos

        oferta.recargo_entrega_seleccionado = self._money(recargo)
        oferta.tiempo_entrega_seleccionado_minutos = tiempo
        oferta.total_final = self._money(oferta.total) + self._money(
            recargo
        )

    def _get_active_local_address(self, local) -> Direccion | None:
        return _shared_get_active_local_address(local)

    def _tiene_local_ubicado(self, db: Session, proveedor_id: int) -> bool:
        """Si tiene una dirección vigente con coordenadas en algún local, sin
        mirar los interruptores de recepción.

        La dirección tiene que estar ACTIVO: una dada de baja no ubica a
        nadie, aunque conserve las coordenadas, así que ese proveedor sí
        necesita cargar una.
        """
        from tdservice.app.models.Proveedor import LocalProveedor

        return db.query(
            db.query(Direccion.id)
            .join(LocalProveedor, Direccion.local_proveedor_id == LocalProveedor.id)
            .filter(
                LocalProveedor.proveedor_id == proveedor_id,
                Direccion.estado == EstadoDireccionEnum.ACTIVO,
                Direccion.latitud.isnot(None),
                Direccion.longitud.isnot(None),
            )
            .exists()
        ).scalar()

    def _assert_solicitud_viva(self, solicitud: "Solicitud") -> None:
        """Mismo chequeo de "sigue vivo" que usan crear y editar una oferta --
        HU-8: create_offer ya lo validaba vía _validate_solicitud_ofertable,
        update_offer no cargaba la Solicitud en ningún momento y dejaba
        editar ofertas sobre pedidos EXPIRADA/CANCELADA."""
        vencida = (
            solicitud.fecha_expiracion is not None
            and solicitud.fecha_expiracion <= datetime.now()
        )
        if solicitud.estado != EstadoSolicitudEnum.ACTIVO or vencida:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Este pedido ya no admite ofertas",
            )

    def _validate_solicitud_ofertable(
        self, db: Session, solicitud_id: int, proveedor_id: int
    ) -> None:
        """Un pedido admite ofertas si sigue vivo y si el proveedor tiene algún
        local dentro de su radio.

        Se valida acá y no solo en el listado porque el listado es una vista:
        un cliente de API que arme el POST a mano se la saltearía.

        Alcanza con que un local esté dentro -- la misma regla que decide qué
        se muestra. Exigir que fuera el local de la oferta dejaría sin poder
        ofertar a la cadena con matriz lejos y sucursal cerca, porque el
        endpoint fija `locales[0]` y el proveedor no elige desde cuál oferta.
        """
        from tdservice.app.models.Solicitud import Solicitud

        solicitud = db.get(Solicitud, solicitud_id)
        if solicitud is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="La solicitud no existe",
            )

        self._assert_solicitud_viva(solicitud)

        # Sin locales que reciban pedidos hay dos causas muy distintas y el
        # proveedor solo puede resolver una: si nunca cargó la ubicación,
        # decirle que la cargue sirve; si la tiene pero apagó la recepción,
        # esa instrucción lo manda a arreglar algo que no está roto.
        if not coordenadas_de_locales(db, proveedor_id):
            if self._tiene_local_ubicado(db, proveedor_id):
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Ninguno de tus locales está recibiendo pedidos",
                )
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Agrega la ubicación de tu local para poder ofertar",
            )

        alcanza = proveedor_alcanza(
            db,
            proveedor_id,
            solicitud.latitud,
            solicitud.longitud,
            solicitud.radio_busqueda_km,
        )
        if not alcanza:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Este pedido está fuera de la zona que cubres",
            )

    def _resolve_distance_km(
        self,
        cliente_lat: float, cliente_lon: float,
        proveedor_lat: float, proveedor_lon: float,
    ) -> tuple[float | None, str | None]:
        """
        Resuelve la distancia entre dos coordenadas (sin tocar `db`/ORM).

        Prioridad:
          1. Google Maps Distance Matrix (modo driving) si hay API key configurada.
          2. Haversine (línea recta) como fallback si Google Maps falla o no está configurado.

        Al no depender de la sesión de SQLAlchemy (que no es thread-safe), es
        seguro llamarla en paralelo (ThreadPoolExecutor) para varias ofertas.
        """
        if DB_CONFIG.google_maps_api_key:
            distancia = get_road_distance_km(
                cliente_lat, cliente_lon, proveedor_lat, proveedor_lon,
                DB_CONFIG.google_maps_api_key,
            )
            if distancia is not None:
                return distancia, "google_driving"

        fallback = calculate_haversine_distance(
            cliente_lat, cliente_lon, proveedor_lat, proveedor_lon
        )
        if fallback is not None:
            return fallback, "haversine"
        return None, None

    def _calculate_and_assign_distance(self, db: Session, oferta: Oferta) -> None:
        """
        Calcula la distancia entre el local del proveedor y la solicitud del cliente
        y la almacena en oferta.distancia_conduccion_km / oferta.modo_calculo_distancia.
        """
        from tdservice.app.models.Solicitud import Solicitud

        solicitud = db.get(Solicitud, oferta.solicitud_id)
        if solicitud is None:
            logger.info("[DISTANCIA] Solicitud no encontrada | oferta_id=%s", oferta.id)
            return

        cliente_lat = solicitud.latitud
        cliente_lon = solicitud.longitud

        direccion = self._get_active_local_address(oferta.local)
        proveedor_lat = direccion.latitud if direccion else None
        proveedor_lon = direccion.longitud if direccion else None

        if (
            cliente_lat is None
            or cliente_lon is None
            or proveedor_lat is None
            or proveedor_lon is None
        ):
            logger.info(
                "[DISTANCIA] Coordenadas incompletas — cliente=(%s,%s) proveedor=(%s,%s) | oferta_id=%s",
                cliente_lat, cliente_lon, proveedor_lat, proveedor_lon, oferta.id,
            )
            return

        distancia, modo = self._resolve_distance_km(
            float(cliente_lat), float(cliente_lon),
            float(proveedor_lat), float(proveedor_lon),
        )
        if distancia is not None:
            oferta.distancia_conduccion_km = distancia
            oferta.modo_calculo_distancia = modo
            logger.info("[DISTANCIA] %s | %.3f km | oferta_id=%s", modo, distancia, oferta.id)

    def recalculate_distances_for_local(self, db: Session, local_id: int) -> None:
        """
        Recalcula distancias de todas las ofertas ACTIVO de un local.
        Llamado cuando el proveedor actualiza las coordenadas de su local.

        Las llamadas HTTP a Maps son independientes entre ofertas, así que se
        resuelven en paralelo (ThreadPoolExecutor) en vez de una por una —
        con N ofertas, el tiempo total pasa de hasta 5*N segundos a ~5s. La
        sesión de SQLAlchemy solo se usa antes/después del paralelismo, nunca
        dentro de los hilos (no es thread-safe).
        """
        from tdservice.app.models.Solicitud import Solicitud

        ofertas = (
            db.query(Oferta)
            .filter(
                Oferta.local_id == local_id,
                Oferta.estado.in_(ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD),
            )
            .all()
        )
        if not ofertas:
            return

        pendientes: list[tuple[Oferta, float, float, float, float]] = []
        for oferta in ofertas:
            solicitud = db.get(Solicitud, oferta.solicitud_id)
            if solicitud is None:
                continue
            direccion = self._get_active_local_address(oferta.local)
            cliente_lat, cliente_lon = solicitud.latitud, solicitud.longitud
            proveedor_lat = direccion.latitud if direccion else None
            proveedor_lon = direccion.longitud if direccion else None
            if (
                cliente_lat is None
                or cliente_lon is None
                or proveedor_lat is None
                or proveedor_lon is None
            ):
                continue
            pendientes.append((
                oferta,
                float(cliente_lat), float(cliente_lon),
                float(proveedor_lat), float(proveedor_lon),
            ))

        if not pendientes:
            db.commit()
            return

        with ThreadPoolExecutor(max_workers=min(8, len(pendientes))) as pool:
            resultados = list(pool.map(
                lambda item: self._resolve_distance_km(item[1], item[2], item[3], item[4]),
                pendientes,
            ))

        for (oferta, *_), (distancia, modo) in zip(pendientes, resultados):
            if distancia is not None:
                oferta.distancia_conduccion_km = distancia
                oferta.modo_calculo_distancia = modo
                logger.info("[DISTANCIA] %s | %.3f km | oferta_id=%s", modo, distancia, oferta.id)

        db.commit()

    def recalculate_distances_for_local_task(self, local_id: int) -> None:
        """Versión para BackgroundTasks: abre su propia sesión (la del
        request ya está cerrada) para no bloquear la respuesta con las
        llamadas HTTP a Google Maps de cada oferta activa del local."""
        db = SessionLocal()
        try:
            self.recalculate_distances_for_local(db, local_id)
        except Exception as exc:
            logger.warning(
                "recalculate_distances_for_local_task error | local_id=%s | %s",
                local_id, exc,
            )
        finally:
            db.close()

    def _build_address_summary(self, direccion: Direccion | None) -> str | None:
        return _shared_build_address_summary(direccion)

    def _build_logistica_schema(self, oferta: Oferta) -> OfertaLogisticaSchema:
        subtotal = self._money(oferta.total)
        retiro_tienda = None
        envio_domicilio = None

        if oferta.ofrece_retiro_tienda:
            retiro_tienda = OfertaEntregaSchema(
                tipo_entrega=TipoEntregaOfertaEnum.RETIRO_TIENDA,
                recargo=Decimal("0.0000"),
                total=subtotal,
                seleccionada=oferta.tipo_entrega_seleccionado
                == TipoEntregaOfertaEnum.RETIRO_TIENDA,
                tiempo_estimado_minutos=oferta.tiempo_retiro_tienda_minutos or 0,
            )

        if oferta.ofrece_envio_domicilio:
            envio_recargo = self._money(oferta.costo_envio_domicilio)
            envio_domicilio = OfertaEnvioSchema(
                tipo_entrega=TipoEntregaOfertaEnum.ENVIO_DOMICILIO,
                tiempo_estimado_minutos=oferta.tiempo_envio_domicilio_minutos or 0,
                recargo=envio_recargo,
                total=subtotal + envio_recargo,
                seleccionada=oferta.tipo_entrega_seleccionado
                == TipoEntregaOfertaEnum.ENVIO_DOMICILIO,
            )

        return OfertaLogisticaSchema(
            retiro_tienda=retiro_tienda,
            envio_domicilio=envio_domicilio,
        )

    def _build_proveedor_info(
        self,
        oferta: Oferta,
        ratings: dict[int, tuple[float, int]] | None = None,
        cumplimiento: dict[int, tuple[float, int]] | None = None,
    ) -> ProveedorInfoSchema | None:
        if not oferta.proveedor:
            return None

        promedio, total = (ratings or {}).get(oferta.proveedor.usuario_id, (None, 0))
        tasa, pedidos = (cumplimiento or {}).get(oferta.proveedor_id, (None, 0))
        # Por debajo del período de gracia no se publica: un porcentaje sobre
        # uno o dos pedidos diría más del azar que del negocio.
        en_gracia = pedidos < DB_CONFIG.cumplimiento_pedidos_gracia
        return ProveedorInfoSchema(
            id=oferta.proveedor.id,
            usuario_id=oferta.proveedor.usuario_id,
            nombre_comercial=oferta.proveedor.nombre_comercial,
            razon_social=oferta.proveedor.razon_social,
            foto_perfil_id=oferta.proveedor.foto_perfil_id,
            calificacion_promedio=round(promedio, 1) if promedio is not None else None,
            calificacion_total=total,
            cumplimiento_porcentaje=(
                None if (tasa is None or en_gracia) else round(tasa * 100)
            ),
            cumplimiento_pedidos=pedidos,
            confirma_manualmente=not oferta.proveedor.acepta_pedidos_automaticamente,
        )

    def _build_local_info(self, oferta: Oferta) -> LocalInfoSchema | None:
        if not oferta.local:
            return None
        return LocalInfoSchema.model_validate(oferta.local)

    def _build_detalles(self, oferta: Oferta) -> list[DetalleOfertaSchema]:
        return [
            DetalleOfertaSchema.model_validate(detalle) for detalle in oferta.detalles
        ]

    def _build_oferta_schema(self, oferta: Oferta) -> OfertaSchema:
        subtotal = self._money(oferta.total)
        total_minimo = self._minimum_total(oferta)
        return OfertaSchema(
            id=oferta.id,
            solicitud_id=oferta.solicitud_id,
            proveedor_id=oferta.proveedor_id,
            local_id=oferta.local_id,
            descripcion=oferta.descripcion,
            subtotal_productos=subtotal,
            total_minimo=total_minimo,
            total_final=self._money(oferta.total_final)
            if oferta.total_final is not None
            else None,
            tipo_entrega_seleccionado=oferta.tipo_entrega_seleccionado,
            logistica=self._build_logistica_schema(oferta),
            acepta_pago_local=oferta.acepta_pago_local,
            acepta_transferencia=oferta.acepta_transferencia,
            imagen_id=oferta.imagen_id,
            imagenes_ids=[i.id for i in oferta.imagenes],
            descripcion_evidencia=oferta.descripcion_evidencia,
            tiene_proforma=oferta.proforma is not None,
            fecha_aceptacion=oferta.fecha_aceptacion,
            fecha_vencimiento_confirmacion=oferta.fecha_vencimiento_confirmacion,
            fecha_vencimiento_reserva=oferta.fecha_vencimiento_reserva,
            estado=oferta.estado,
            created_at=oferta.created_at,
            updated_at=oferta.updated_at,
            detalles=self._build_detalles(oferta),
            distancia_conduccion_km=oferta.distancia_conduccion_km,
            modo_calculo_distancia=oferta.modo_calculo_distancia,
        )

    def _build_oferta_list_schema(self, oferta: Oferta) -> OfertaListSchema:
        subtotal = self._money(oferta.total)
        total_minimo = self._minimum_total(oferta)
        return OfertaListSchema(
            id=oferta.id,
            solicitud_id=oferta.solicitud_id,
            proveedor_id=oferta.proveedor_id,
            local_id=oferta.local_id,
            descripcion=oferta.descripcion,
            subtotal_productos=subtotal,
            total_minimo=total_minimo,
            total_final=self._money(oferta.total_final)
            if oferta.total_final is not None
            else None,
            tipo_entrega_seleccionado=oferta.tipo_entrega_seleccionado,
            logistica=self._build_logistica_schema(oferta),
            acepta_pago_local=oferta.acepta_pago_local,
            acepta_transferencia=oferta.acepta_transferencia,
            imagen_id=oferta.imagen_id,
            imagenes_ids=[i.id for i in oferta.imagenes],
            descripcion_evidencia=oferta.descripcion_evidencia,
            tiene_proforma=oferta.proforma is not None,
            fecha_aceptacion=oferta.fecha_aceptacion,
            fecha_vencimiento_confirmacion=oferta.fecha_vencimiento_confirmacion,
            fecha_vencimiento_reserva=oferta.fecha_vencimiento_reserva,
            estado=oferta.estado,
            created_at=oferta.created_at,
            updated_at=oferta.updated_at,
            distancia_conduccion_km=oferta.distancia_conduccion_km,
            modo_calculo_distancia=oferta.modo_calculo_distancia,
        )

    def create_offer(
        self,
        db: Session,
        offer_data: OfertaCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaSchema:
        # Solo bloquea si ya existe una oferta "viva" (activa o ya
        # comprometida) para esta solicitud. Una oferta RECHAZADA (el
        # cliente la rechazó puntualmente), CANCELADA (el proveedor la
        # retiró) o INACTIVO (perdió contra otra oferta aceptada) no debe
        # impedir volver a ofertar — sin este filtro, un proveedor cuya
        # oferta fue rechazada queda bloqueado para siempre en esa
        # solicitud, aunque la lista de "pedidos disponibles" (que sí
        # filtra por ACTIVO) se la vuelva a mostrar.
        user_offers = (
            db.query(Oferta)
            .filter(
                Oferta.proveedor_id == offer_data.proveedor_id,
                Oferta.solicitud_id == offer_data.solicitud_id,
                Oferta.estado.in_(ESTADOS_OFERTA_BLOQUEAN_NUEVA),
            )
            .all()
        )
        if user_offers:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Ya tienes una oferta para esta solicitud",
            )

        if offer_data.proveedor_id is None or offer_data.local_id is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Proveedor y local son requeridos para crear la oferta",
            )

        self._validate_solicitud_ofertable(
            db, offer_data.solicitud_id, offer_data.proveedor_id
        )

        self._validate_detail_totals(
            offer_data.subtotal_productos, offer_data.detalles
        )

        self._validar_cantidad_fotos(db, offer_data.imagenes_base64)

        try:
            oferta = Oferta(
                solicitud_id=offer_data.solicitud_id,
                proveedor_id=offer_data.proveedor_id,
                local_id=offer_data.local_id,
                descripcion=offer_data.descripcion,
                total=self._money(offer_data.subtotal_productos),
                ofrece_retiro_tienda=offer_data.logistica.retiro_tienda is not None,
                ofrece_envio_domicilio=offer_data.logistica.envio_domicilio
                is not None,
                tiempo_retiro_tienda_minutos=(
                    offer_data.logistica.retiro_tienda.tiempo_estimado_minutos
                    if offer_data.logistica.retiro_tienda is not None
                    else 0
                ),
                tiempo_envio_domicilio_minutos=(
                    offer_data.logistica.envio_domicilio.tiempo_estimado_minutos
                    if offer_data.logistica.envio_domicilio is not None
                    else None
                ),
                costo_envio_domicilio=(
                    self._money(offer_data.logistica.envio_domicilio.recargo)
                    if offer_data.logistica.envio_domicilio is not None
                    else None
                ),
                acepta_pago_local=offer_data.acepta_pago_local,
                acepta_transferencia=offer_data.acepta_transferencia,
                estado=EstadoOfertaEnum.ACTIVO,
            )
            oferta = create_offer(db, oferta, commit=False)
            db.flush()  # asigna ID y carga relaciones necesarias para el cálculo

            self._reemplazar_imagenes(db, oferta, offer_data.imagenes_base64)
            oferta.descripcion_evidencia = offer_data.descripcion_evidencia
            self._reemplazar_proforma(
                db,
                oferta,
                offer_data.proforma_pdf_base64,
                offer_data.proforma_nombre_archivo,
            )

            self._calculate_and_assign_distance(db, oferta)

            for detalle_data in offer_data.detalles:
                detalle = DetalleOferta(
                    oferta_id=oferta.id,
                    nombre_producto=detalle_data.nombre_producto,
                    descripcion_producto=detalle_data.descripcion_producto,
                    precio_unitario=detalle_data.precio_unitario,
                    cantidad=detalle_data.cantidad,
                    subtotal_linea=detalle_data.subtotal_linea,
                )
                create_offer_detail(db, detalle, commit=False)

            db.commit()
            db.refresh(oferta)
            oferta.detalles

            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=oferta.solicitud.cliente_id if oferta.solicitud else None,
                proveedor_id=oferta.proveedor_id,
                evento="oferta_creada",
                solicitud_id=oferta.solicitud_id,
                oferta_id=oferta.id,
                estado_oferta=oferta.estado.value,
            ))

            if background_tasks is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="new_offer_to_client_notify",
                    args=(
                        oferta.id,
                        oferta.proveedor_id,
                        oferta.solicitud_id,
                        len(oferta.detalles),
                        f"{float(oferta.total):.2f}",
                    ),
                    background_tasks=background_tasks,
                ))
            return self._build_oferta_schema(oferta)

        except IntegrityError as e:
            db.rollback()
            error_msg = str(e.orig) if hasattr(e, "orig") else str(e)
            # El chequeo de "ya tenés una oferta viva" de arriba es
            # SELECT-then-INSERT: dos requests concurrentes (dos operarios
            # del mismo negocio) pueden pasarlo ambos antes de que
            # cualquiera confirme. `uq_ofertas_proveedor_solicitud_viva`
            # (migración 106) es la red de seguridad a nivel de dato -- acá
            # se traduce a un 400 legible en vez del texto crudo de Postgres.
            if "uq_ofertas_proveedor_solicitud_viva" in error_msg:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Ya tienes una oferta para esta solicitud",
                )
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Error de integridad en la base de datos: {error_msg}",
            )
        except HTTPException:
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al crear la oferta: {e!s}",
            )

    def update_offer(
        self,
        db: Session,
        offer_id: int,
        offer_data: OfertaUpdateRequest,
        proveedor_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaSchema:
        oferta = get_offer_by_id(db, offer_id)
        if not oferta:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Oferta con ID {offer_id} no encontrada",
            )

        if oferta.proveedor_id != proveedor_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN, detail="Acceso denegado"
            )

        if oferta.estado != EstadoOfertaEnum.ACTIVO:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Solo se pueden editar ofertas en estado ACTIVO",
            )

        # HU-8: OfertaUpdateRequest no deja cambiar local_id ni solicitud_id,
        # así que el radio no puede quedar mal por esta vía -- lo que faltaba
        # era comprobar que el pedido siga vivo (create_offer ya lo hacía).
        from tdservice.app.models.Solicitud import Solicitud

        solicitud = db.get(Solicitud, oferta.solicitud_id)
        if solicitud is not None:
            self._assert_solicitud_viva(solicitud)

        subtotal_to_validate = (
            offer_data.subtotal_productos
            if offer_data.subtotal_productos is not None
            else oferta.total
        )
        detalles_to_validate = (
            offer_data.detalles
            if offer_data.detalles is not None
            else oferta.detalles
            if offer_data.subtotal_productos is not None
            else None
        )
        self._validate_detail_totals(subtotal_to_validate, detalles_to_validate)

        acepta_pago_local_efectivo = (
            offer_data.acepta_pago_local
            if offer_data.acepta_pago_local is not None
            else oferta.acepta_pago_local
        )
        acepta_transferencia_efectivo = (
            offer_data.acepta_transferencia
            if offer_data.acepta_transferencia is not None
            else oferta.acepta_transferencia
        )
        envio_domicilio_efectivo = (
            offer_data.logistica.envio_domicilio is not None
            if offer_data.logistica is not None
            else oferta.ofrece_envio_domicilio
        )
        if not acepta_pago_local_efectivo and not acepta_transferencia_efectivo:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Debes aceptar al menos un método de pago",
            )
        if (
            acepta_pago_local_efectivo
            and not acepta_transferencia_efectivo
            and envio_domicilio_efectivo
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Si solo aceptas pago en el local, no puedes ofrecer envío a domicilio",
            )

        # Evidencia efectiva tras aplicar el update parcial: None = sin
        # cambios (se mira lo que ya tenía la oferta), "" = se borró.
        tiene_foto_efectiva = (
            bool(offer_data.imagenes_base64)
            if offer_data.imagenes_base64 is not None
            else bool(oferta.imagenes)
        )
        descripcion_evidencia_efectiva = (
            offer_data.descripcion_evidencia
            if offer_data.descripcion_evidencia is not None
            else oferta.descripcion_evidencia
        )
        tiene_descripcion_efectiva = bool(
            descripcion_evidencia_efectiva and descripcion_evidencia_efectiva.strip()
        )
        tiene_proforma_efectiva = (
            bool(offer_data.proforma_pdf_base64)
            if offer_data.proforma_pdf_base64 is not None
            else oferta.proforma is not None
        )
        if not (
            tiene_foto_efectiva
            or tiene_descripcion_efectiva
            or tiene_proforma_efectiva
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=(
                    "La oferta debe tener al menos una foto, una proforma "
                    "en PDF o una descripción de lo que ofreces"
                ),
            )

        try:
            if offer_data.descripcion is not None:
                oferta.descripcion = offer_data.descripcion

            if offer_data.subtotal_productos is not None:
                oferta.total = self._money(offer_data.subtotal_productos)

            if offer_data.acepta_pago_local is not None:
                oferta.acepta_pago_local = offer_data.acepta_pago_local

            if offer_data.acepta_transferencia is not None:
                oferta.acepta_transferencia = offer_data.acepta_transferencia

            if offer_data.logistica is not None:
                oferta.ofrece_retiro_tienda = (
                    offer_data.logistica.retiro_tienda is not None
                )
                oferta.ofrece_envio_domicilio = (
                    offer_data.logistica.envio_domicilio is not None
                )
                oferta.tiempo_retiro_tienda_minutos = (
                    offer_data.logistica.retiro_tienda.tiempo_estimado_minutos
                    if offer_data.logistica.retiro_tienda is not None
                    else 0
                )

                if offer_data.logistica.envio_domicilio is not None:
                    oferta.tiempo_envio_domicilio_minutos = (
                        offer_data.logistica.envio_domicilio.tiempo_estimado_minutos
                    )
                    oferta.costo_envio_domicilio = self._money(
                        offer_data.logistica.envio_domicilio.recargo
                    )
                else:
                    oferta.tiempo_envio_domicilio_minutos = None
                    oferta.costo_envio_domicilio = None

            if offer_data.imagenes_base64 is not None:
                self._validar_cantidad_fotos(db, offer_data.imagenes_base64)
                self._reemplazar_imagenes(db, oferta, offer_data.imagenes_base64)

            if offer_data.descripcion_evidencia is not None:
                oferta.descripcion_evidencia = offer_data.descripcion_evidencia

            if offer_data.proforma_pdf_base64 is not None:
                self._reemplazar_proforma(
                    db,
                    oferta,
                    offer_data.proforma_pdf_base64,
                    offer_data.proforma_nombre_archivo,
                )

            if offer_data.detalles is not None:
                db.query(DetalleOferta).filter(
                    DetalleOferta.oferta_id == oferta.id
                ).delete()

                for detalle_data in offer_data.detalles:
                    detalle = DetalleOferta(
                        oferta_id=oferta.id,
                        nombre_producto=detalle_data.nombre_producto,
                        descripcion_producto=detalle_data.descripcion_producto,
                        precio_unitario=detalle_data.precio_unitario,
                        cantidad=detalle_data.cantidad,
                        subtotal_linea=detalle_data.subtotal_linea,
                    )
                    create_offer_detail(db, detalle, commit=False)

            self._apply_selected_delivery_snapshot(oferta)
            oferta = update_offer(db, oferta, commit=False)

            db.commit()
            db.refresh(oferta)
            oferta.detalles

            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=oferta.solicitud.cliente_id if oferta.solicitud else None,
                proveedor_id=oferta.proveedor_id,
                evento="oferta_actualizada",
                solicitud_id=oferta.solicitud_id,
                oferta_id=oferta.id,
                estado_oferta=oferta.estado.value,
            ))

            if background_tasks is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="offer_updated_to_client_notify",
                    args=(
                        oferta.id,
                        oferta.proveedor_id,
                        oferta.solicitud_id,
                        f"{float(oferta.total):.2f}",
                    ),
                    background_tasks=background_tasks,
                ))

            from tdservice.app.services.chat_service import (
                ChatService as _ChatService,
            )
            from tdservice.app.services.chat_service import (
                _schedule_notify,
            )

            _schedule_notify(
                _ChatService().notify_oferta_actualizada(oferta.id, proveedor_id)
            )

            return self._build_oferta_schema(oferta)

        except IntegrityError as e:
            db.rollback()
            error_msg = str(e.orig) if hasattr(e, "orig") else str(e)
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Error de integridad en la base de datos: {error_msg}",
            )
        except HTTPException:
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al actualizar la oferta: {e!s}",
            )

    def cancelar_oferta(
        self,
        db: Session,
        offer_id: int,
        proveedor_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaSchema:
        """
        Cancela una oferta por parte del proveedor que la emitió, antes de
        que el cliente la haya aceptado.
        """
        oferta = get_offer_by_id(db, offer_id)
        if not oferta:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Oferta con ID {offer_id} no encontrada",
            )

        if oferta.proveedor_id != proveedor_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN, detail="Acceso denegado"
            )

        # Una oferta congelada (perdió contra una reserva que aún puede caerse)
        # sigue siendo retirable por su proveedor; una reservada también, y al
        # retirarla hay que devolverle sus opciones al cliente.
        cancelables = {
            EstadoOfertaEnum.ACTIVO,
            EstadoOfertaEnum.EN_ESPERA,
            EstadoOfertaEnum.RESERVADA,
        }
        if oferta.estado not in cancelables:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Esta oferta ya no se puede cancelar",
            )

        era_reserva = oferta.estado == EstadoOfertaEnum.RESERVADA

        try:
            oferta.estado = EstadoOfertaEnum.CANCELADA
            oferta = update_offer(db, oferta, commit=False)
            if era_reserva:
                from tdservice.app.services.request_service import RequestService

                RequestService().liberar_reserva(db, oferta.id)
            db.commit()
            db.refresh(oferta)
            oferta.detalles

            if background_tasks is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="offer_updated_to_client_notify",
                    args=(
                        oferta.id,
                        oferta.proveedor_id,
                        oferta.solicitud_id,
                        f"{float(oferta.total):.2f}",
                    ),
                    background_tasks=background_tasks,
                ))

            from tdservice.app.services.chat_service import (
                ChatService as _ChatService,
            )
            from tdservice.app.services.chat_service import (
                _schedule_notify,
            )

            _schedule_notify(
                _ChatService().notify_oferta_actualizada(oferta.id, proveedor_id)
            )

            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=oferta.solicitud.cliente_id if oferta.solicitud else None,
                proveedor_id=oferta.proveedor_id,
                evento="reserva_liberada" if era_reserva else "oferta_cancelada",
                solicitud_id=oferta.solicitud_id,
                oferta_id=oferta.id,
                estado_oferta=oferta.estado.value,
            ))

            return self._build_oferta_schema(oferta)

        except HTTPException:
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al cancelar la oferta: {e!s}",
            )

    def estimar_distancia_para_oferta(
        self, db: Session, solicitud_id: int, local_id: int, proveedor
    ) -> DistanciaEstimadaSchema:
        """Distancia entre el cliente y el local ANTES de crear la oferta --
        mismo cálculo que `_calculate_and_assign_distance` corre después de
        crearla, adelantado para que el proveedor decida el costo de envío
        con ese dato a la vista en vez de a ciegas.

        Exige la misma elegibilidad que `create_offer` (mismo chequeo de
        radio/vigencia) -- sin esto, cualquier proveedor autenticado podía
        pedir la distancia hacia cualquier solicitud_id ajena, filtrando la
        ubicación del cliente aunque estuviera fuera de su zona o el pedido
        ya no admitiera ofertas.
        """
        from tdservice.app.models.Proveedor import LocalProveedor
        from tdservice.app.models.Solicitud import Solicitud

        local = (
            db.query(LocalProveedor)
            .filter(
                LocalProveedor.id == local_id,
                LocalProveedor.proveedor_id == proveedor.id,
            )
            .first()
        )
        if local is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Local no encontrado",
            )

        self._validate_solicitud_ofertable(db, solicitud_id, proveedor.id)
        solicitud = db.get(Solicitud, solicitud_id)

        assert solicitud is not None

        direccion = self._get_active_local_address(local)
        if (
            direccion is None
            or solicitud.latitud is None
            or solicitud.longitud is None
        ):
            return DistanciaEstimadaSchema()

        distancia, modo = self._resolve_distance_km(
            float(solicitud.latitud), float(solicitud.longitud),
            float(direccion.latitud), float(direccion.longitud),
        )
        return DistanciaEstimadaSchema(distancia_km=distancia, modo_calculo=modo)

    def get_offer_readiness(self, db: Session, proveedor) -> OfferReadinessSchema:
        """
        Verifica los prerequisitos del proveedor para emitir ofertas.

        La cuenta bancaria es bloqueante; las coordenadas del local solo
        se informan (sin ellas la oferta pierde posicionamiento en el
        listado del cliente).
        """
        from tdservice.app.repository.cuenta_repository import get_by_proveedor_id

        tiene_cuenta = len(get_by_proveedor_id(db, proveedor.id)) > 0

        local_con_coordenadas = False
        for local in proveedor.locales or []:
            direccion = self._get_active_local_address(local)
            if (
                direccion is not None
                and direccion.latitud is not None
                and direccion.longitud is not None
            ):
                local_con_coordenadas = True
                break

        return OfferReadinessSchema(
            tiene_cuenta_bancaria=tiene_cuenta,
            local_con_coordenadas=local_con_coordenadas,
            puede_ofertar=tiene_cuenta,
        )

    def get_my_offers(
        self,
        db: Session,
        proveedor_id: int,
        page: int = 1,
        limit: int = 10,
        estados: list[EstadoOfertaEnum] | None = None,
        solicitud_id: int | None = None,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
        local_id: int | None = None,
    ) -> PaginatedOffersResponse:
        ofertas, total_count = get_offers_by_proveedor_id(
            db, proveedor_id, page, limit, estados, solicitud_id,
            fecha_desde, fecha_hasta, local_id,
        )
        items = [self._build_oferta_list_schema(oferta) for oferta in ofertas]
        total_pages = ceil(total_count / limit) if total_count > 0 else 0

        return PaginatedOffersResponse(
            items=items,
            page=page,
            limit=limit,
            total=total_count,
            total_pages=total_pages,
        )

    def get_offers_for_request_ordered(
        self,
        db: Session,
        solicitud_id: int,
        cliente_id: int,
    ) -> OfertasOrdenadasResponse:
        ofertas, solicitud = get_offers_by_solicitud_id(db, solicitud_id)

        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Solicitud con ID {solicitud_id} no encontrada",
            )

        if solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado: no tienes permiso para ver las ofertas de esta solicitud",
            )

        if not ofertas:
            return OfertasOrdenadasResponse(
                ofertas=[],
                total_ofertas=0,
                solicitud_id=solicitud_id,
            )

        cliente_lat = solicitud.latitud
        cliente_lon = solicitud.longitud
        ofertas_con_distancia: list[tuple[Oferta, float | None]] = []

        for oferta in ofertas:
            if oferta.distancia_conduccion_km is not None:
                distancia = float(oferta.distancia_conduccion_km)
            else:
                direccion_principal = self._get_active_local_address(oferta.local)
                proveedor_lat = direccion_principal.latitud if direccion_principal else None
                proveedor_lon = direccion_principal.longitud if direccion_principal else None
                distancia = calculate_haversine_distance(
                    cliente_lat, cliente_lon, proveedor_lat, proveedor_lon
                )
            ofertas_con_distancia.append((oferta, distancia))

        ordenadas = self._compute_recomendado_order(db, ofertas_con_distancia)
        ratings = get_promedios_by_evaluados(
            db,
            [o.proveedor.usuario_id for o, _, _ in ordenadas if o.proveedor],
        )
        cumplimiento = get_cumplimiento_by_proveedores(
            db, list({o.proveedor_id for o, _, _ in ordenadas if o.proveedor_id})
        )
        ofertas_ordenadas = [
            self._build_oferta_ordenada_schema(o, d, s, ratings, cumplimiento)
            for o, d, s in ordenadas
        ]

        return OfertasOrdenadasResponse(
            ofertas=ofertas_ordenadas,
            total_ofertas=len(ofertas_ordenadas),
            solicitud_id=solicitud_id,
        )

    def build_oferta_ordenada_schema(
        self,
        oferta: Oferta,
        distancia: float | None = None,
        score: float | None = None,
        ratings: dict[int, tuple[float, int]] | None = None,
        precio_visible: bool = True,
    ) -> OfertaOrdenadaSchema:
        return self._build_oferta_ordenada_schema(
            oferta, distancia, score, ratings, precio_visible=precio_visible
        )

    def _build_oferta_ordenada_schema(
        self,
        oferta: Oferta,
        distancia: float | None,
        score: float | None,
        ratings: dict[int, tuple[float, int]] | None = None,
        cumplimiento: dict[int, tuple[float, int]] | None = None,
        precio_visible: bool = True,
    ) -> OfertaOrdenadaSchema:
        # Cliente en Nivel 0 / Nivel 1 no aprobado: el precio real ni se
        # calcula, para no tenerlo de paso en la respuesta serializada.
        subtotal = self._money(oferta.total) if precio_visible else None
        total_minimo = self._minimum_total(oferta) if precio_visible else None
        total_final = (
            self._money(oferta.total_final)
            if precio_visible and oferta.total_final is not None
            else None
        )
        # Preferir el valor almacenado en DB; usar el calculado en memoria como fallback
        distancia_final = (
            float(oferta.distancia_conduccion_km)
            if oferta.distancia_conduccion_km is not None
            else distancia
        )
        modo = oferta.modo_calculo_distancia if oferta.distancia_conduccion_km is not None else None
        return OfertaOrdenadaSchema(
            id=oferta.id,
            solicitud_id=oferta.solicitud_id,
            proveedor_id=oferta.proveedor_id,
            local_id=oferta.local_id,
            descripcion=oferta.descripcion,
            subtotal_productos=subtotal,
            total_minimo=total_minimo,
            total_final=total_final,
            precio_visible=precio_visible,
            tipo_entrega_seleccionado=oferta.tipo_entrega_seleccionado,
            logistica=self._build_logistica_schema(oferta),
            acepta_pago_local=oferta.acepta_pago_local,
            acepta_transferencia=oferta.acepta_transferencia,
            imagen_id=oferta.imagen_id,
            imagenes_ids=[i.id for i in oferta.imagenes],
            descripcion_evidencia=oferta.descripcion_evidencia,
            tiene_proforma=oferta.proforma is not None,
            fecha_aceptacion=oferta.fecha_aceptacion,
            fecha_vencimiento_confirmacion=oferta.fecha_vencimiento_confirmacion,
            fecha_vencimiento_reserva=oferta.fecha_vencimiento_reserva,
            estado=oferta.estado,
            created_at=oferta.created_at,
            updated_at=oferta.updated_at,
            detalles=self._build_detalles(oferta),
            distancia_conduccion_km=distancia_final,
            modo_calculo_distancia=modo,
            score_ponderado=round(score, 4) if score is not None else None,
            proveedor=self._build_proveedor_info(oferta, ratings, cumplimiento),
            local=self._build_local_info(oferta),
            solicitud_fecha_expiracion=(
                oferta.solicitud.fecha_expiracion if oferta.solicitud else None
            ),
        )

    def _cumplimiento_para_ranking(
        self, db: Session, ofertas: list[Oferta]
    ) -> tuple[dict[int, float], float]:
        """Tasa de cumplimiento por proveedor y el valor a usar para quienes
        todavía no tienen historia suficiente.

        Los que están en período de gracia toman el promedio de los demás en
        esta misma solicitud: castigarlos por no tener historia los dejaría
        sin poder construirla nunca, y regalarles un 100% los pondría por
        encima de quienes sí cumplieron.
        """
        proveedor_ids = list({o.proveedor_id for o in ofertas if o.proveedor_id})
        medidos = get_cumplimiento_by_proveedores(db, proveedor_ids)

        con_historia = {
            pid: tasa
            for pid, (tasa, total) in medidos.items()
            if total >= DB_CONFIG.cumplimiento_pedidos_gracia
        }
        neutro = (
            sum(con_historia.values()) / len(con_historia) if con_historia else 1.0
        )
        return con_historia, neutro

    def _compute_recomendado_order(
        self,
        db: Session,
        ofertas_con_distancia: list[tuple[Oferta, float | None]],
    ) -> list[tuple[Oferta, float | None, float | None]]:
        """
        Ordena ofertas usando el algoritmo ponderado (pesos configurables,
        ver `peso_precio_oferta`/`peso_distancia_oferta`/
        `peso_cumplimiento_oferta` en `core/config.py`; default 60% precio +
        25% distancia + 15% cumplimiento).

        Normalización min-max sobre el subconjunto recibido.
        Ofertas sin ubicación (distancia=None) van al final ordenadas por precio.
        Retorna lista de (oferta, distancia_km, score) ya ordenada.
        """
        ofertas_con_ubicacion = [(o, d) for o, d in ofertas_con_distancia if d is not None]
        ofertas_sin_ubicacion = [(o, d) for o, d in ofertas_con_distancia if d is None]

        resultado: list[tuple[Oferta, float | None, float | None]] = []

        cumplimiento, neutro = self._cumplimiento_para_ranking(
            db, [o for o, _ in ofertas_con_distancia]
        )

        if ofertas_con_ubicacion:
            precios = [float(self._minimum_total(o)) for o, _ in ofertas_con_ubicacion]
            distancias = [d for _, d in ofertas_con_ubicacion]  # d is not None aquí

            min_precio = min(precios)
            max_precio = max(precios)
            min_distancia = min(distancias)
            max_distancia = max(distancias)

            con_score: list[tuple[Oferta, float, float]] = []
            for oferta, distancia in ofertas_con_ubicacion:
                precio = float(self._minimum_total(oferta))
                precio_norm = (
                    0.0 if max_precio == min_precio
                    else (precio - min_precio) / (max_precio - min_precio)
                )
                distancia_norm = (
                    0.0 if max_distancia == min_distancia
                    else (distancia - min_distancia) / (max_distancia - min_distancia)
                )
                # Invertido: en este score menor es mejor, y cumplir más debe
                # acercar la oferta al principio, no alejarla.
                incumplimiento = 1.0 - cumplimiento.get(oferta.proveedor_id, neutro)
                score = (
                    precio_norm * DB_CONFIG.peso_precio_oferta
                    + distancia_norm * DB_CONFIG.peso_distancia_oferta
                    + incumplimiento * DB_CONFIG.peso_cumplimiento_oferta
                )
                con_score.append((oferta, distancia, score))

            con_score.sort(key=lambda x: (x[2], x[0].created_at))
            resultado.extend(con_score)

        ofertas_sin_ubicacion.sort(
            key=lambda x: (float(self._minimum_total(x[0])), x[0].created_at)
        )
        for oferta, _ in ofertas_sin_ubicacion:
            resultado.append((oferta, None, None))

        return resultado

    def get_offers_for_request_filtered(
        self,
        db: Session,
        solicitud_id: int,
        cliente_id: int,
        orden: OrdenOfertasEnum = OrdenOfertasEnum.MEJOR_PRECIO,
        modalidad: ModalidadEntregaEnum = ModalidadEntregaEnum.TODAS,
        page: int = 1,
        limit: int = 10,
    ) -> OfertasOrdenadasPaginadasResponse:
        """
        Retorna ofertas de una solicitud filtradas por modalidad de entrega,
        ordenadas según el criterio indicado, con paginación.

        El cliente solo puede ver sus propias solicitudes.
        """
        ofertas, solicitud = get_offers_by_solicitud_id(db, solicitud_id)

        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Solicitud con ID {solicitud_id} no encontrada",
            )

        if solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado: no tienes permiso para ver las ofertas de esta solicitud",
            )

        # Nivel 0 / Nivel 1 no aprobado: puede ver que le ofertaron, pero no
        # el precio -- recién lo desbloquea al completar Nivel 1.
        cliente = db.query(Cliente).filter(Cliente.id == cliente_id).first()
        precio_visible = bool(
            cliente and cliente.nivel_registro == NivelRegistroClienteEnum.N1_APROBADO
        )

        cliente_lat = solicitud.latitud
        cliente_lon = solicitud.longitud
        ofertas_con_distancia: list[tuple[Oferta, float | None]] = []

        for oferta in ofertas:
            if oferta.distancia_conduccion_km is not None:
                distancia = float(oferta.distancia_conduccion_km)
            else:
                direccion_principal = self._get_active_local_address(oferta.local)
                proveedor_lat = direccion_principal.latitud if direccion_principal else None
                proveedor_lon = direccion_principal.longitud if direccion_principal else None
                distancia = calculate_haversine_distance(
                    cliente_lat, cliente_lon, proveedor_lat, proveedor_lon
                )
            ofertas_con_distancia.append((oferta, distancia))

        if modalidad == ModalidadEntregaEnum.DOMICILIO:
            ofertas_con_distancia = [
                (o, d) for o, d in ofertas_con_distancia if o.ofrece_envio_domicilio
            ]
        elif modalidad == ModalidadEntregaEnum.RETIRO_LOCAL:
            ofertas_con_distancia = [
                (o, d) for o, d in ofertas_con_distancia if o.ofrece_retiro_tienda
            ]

        ordenadas: list[tuple[Oferta, float | None, float | None]]

        if orden == OrdenOfertasEnum.MEJOR_PRECIO:
            tmp = sorted(
                ofertas_con_distancia,
                key=lambda x: (float(self._minimum_total(x[0])), x[0].created_at),
            )
            ordenadas = [(o, d, None) for o, d in tmp]

        elif orden == OrdenOfertasEnum.MAS_CERCANO:
            con_ubic = [(o, d) for o, d in ofertas_con_distancia if d is not None]
            sin_ubic = [(o, d) for o, d in ofertas_con_distancia if d is None]
            con_ubic.sort(key=lambda x: (x[1], x[0].created_at))
            sin_ubic.sort(
                key=lambda x: (float(self._minimum_total(x[0])), x[0].created_at)
            )
            ordenadas = [(o, d, None) for o, d in con_ubic + sin_ubic]

        elif orden == OrdenOfertasEnum.MEJOR_TIEMPO:
            # Ofertas sin ningún tiempo estimado van al final -- no hay forma
            # de saber si son rápidas, así que no se les da el beneficio de
            # la duda ordenándolas primero.
            def _tiempo_sort_key(x: tuple[Oferta, float | None]) -> tuple[bool, int, datetime]:
                tiempo = self._minimum_tiempo(x[0])
                return (tiempo is None, tiempo or 0, x[0].created_at)

            tmp = sorted(ofertas_con_distancia, key=_tiempo_sort_key)
            ordenadas = [(o, d, None) for o, d in tmp]

        else:  # RECOMENDADO
            ordenadas = self._compute_recomendado_order(db, ofertas_con_distancia)

        # Paginar en memoria (el ordenamiento requiere todos los registros)
        total = len(ordenadas)
        total_pages = ceil(total / limit) if total > 0 else 0
        start = (page - 1) * limit
        pagina = ordenadas[start : start + limit]

        ratings = get_promedios_by_evaluados(
            db,
            [o.proveedor.usuario_id for o, _, _ in pagina if o.proveedor],
        )
        items = [
            self._build_oferta_ordenada_schema(
                o, d, s, ratings, precio_visible=precio_visible
            )
            for o, d, s in pagina
        ]

        return OfertasOrdenadasPaginadasResponse(
            items=items,
            page=page,
            limit=limit,
            total=total,
            total_pages=total_pages,
            solicitud_id=solicitud_id,
            orden=orden,
            modalidad=modalidad,
        )


def get_offer_service() -> IOfferService:
    return OfferService()
