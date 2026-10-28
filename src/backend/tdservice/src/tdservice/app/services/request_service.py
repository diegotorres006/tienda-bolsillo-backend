import logging
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal
from math import ceil
from typing import ClassVar

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy import or_
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.orm import Session

from tdservice.app.core.events import (
    NotificationDispatchEvent,
    PedidoActualizadoEvent,
    event_bus,
)
from tdservice.app.models import (
    Cliente,
    EstadoOfertaEnum,
    EstadoSolicitudEnum,
    LocalProveedor,
    Oferta,
    ReclamoSolicitud,
    Solicitud,
    TipoEntregaOfertaEnum,
    TipoSolicitudEnum,
)
from tdservice.app.models.enums import (
    ESTADOS_OFERTA_BLOQUEAN_NUEVA,
    ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD,
)
from tdservice.app.models.Solicitud import RADIO_BUSQUEDA_DEFECTO_KM
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.repository.proveedor_cercania_repository import (
    contar_proveedores_en_radio,
    proveedor_alcanza,
    usuarios_proveedores_en_radio,
)
from tdservice.app.repository.request_repository import (
    close_expired_requests as close_expired_requests_repo,
)
from tdservice.app.repository.request_repository import (
    create_solicitud,
    create_solicitud_descartada,
    delete_solicitud,
    get_active_categories_by_ids,
    get_cliente_direccion_by_id,
    get_dismissed_solicitud_ids,
    get_filtered_requests,
    get_ofertas_aceptadas_pendientes_pago,
    get_requests_by_cliente_id,
    get_solicitud_by_id,
    get_solicitud_by_id_for_update,
    limpiar_proveedores_avisados,
    update_solicitud,
    usuarios_ya_avisados,
)
from tdservice.app.schemas.request.oferta import OfertaAcceptRequest
from tdservice.app.schemas.request.solicitud import (
    SolicitudCreateRequest,
)
from tdservice.app.schemas.response.oferta import OfertaOrdenadaSchema
from tdservice.app.schemas.response.solicitud import (
    CategoriaResumenSchema,
    OfertaPendientePagoItem,
    PaginatedOfertasPendientesPagoResponse,
    PaginatedRequestsResponse,
    SolicitudCreateResponse,
    SolicitudDescartadaSchema,
    SolicitudDireccionEntregaSchema,
    SolicitudListSchema,
    SolicitudReclamoSchema,
)
from tdservice.app.services.chat_service import ChatService as _ChatService
from tdservice.app.services.geo_reverse_service import get_geo_reverse_service
from tdservice.app.services.interfaces.request_service import IRequestService
from tdservice.app.services.offer_service import OfferService
from tdservice.app.services.solicitud_direccion_entrega import (
    build_solicitud_direccion_entrega_schema,
)
from tdservice.app.utils.imagen_policy import validar_cantidad

logger = logging.getLogger(__name__)


def _texto_opcional(valor: str | None) -> str | None:
    """Calle y número son opcionales: "" y "   " equivalen a no haberlos
    llenado y deben persistirse como NULL, no como texto vacío."""
    if valor is None:
        return None
    limpio = valor.strip()
    return limpio or None


_TITULO_MAX_LEN = 60


def _derivar_titulo(descripcion: str | None) -> str:
    """Título mostrado en listados, detalle y notificaciones -- se calcula
    acá, del lado del servidor, a partir de lo que el cliente escribió en
    la descripción, en vez de dejar que el frontend mande la categoría
    elegida como si fuera el nombre del pedido (eso confundía tanto al
    cliente como al proveedor, sobre todo en las notificaciones push, que
    leen este mismo campo tal cual). Centralizarlo acá corrige de una sola
    vez todos los lugares que ya leen `Solicitud.titulo` -- plantillas de
    notificación incluidas -- sin tener que tocarlos uno por uno.
    """
    texto = (descripcion or "").strip()
    if not texto:
        return "Pedido"
    if len(texto) <= _TITULO_MAX_LEN:
        return texto
    recorte = texto[:_TITULO_MAX_LEN].rsplit(" ", 1)[0].strip()
    if not recorte:
        recorte = texto[:_TITULO_MAX_LEN]
    return f"{recorte}…"


class RequestService(IRequestService):
    @staticmethod
    def _validar_cantidad_fotos(db: Session, fotos: list[str]) -> None:
        validar_cantidad(
            fotos, int(get_valor(db, "pedido_imagenes_max", 10)), "a un pedido"
        )

    def _build_direccion_entrega_schema(self, solicitud) -> SolicitudDireccionEntregaSchema | None:
        return build_solicitud_direccion_entrega_schema(solicitud)

    def _build_categoria_schemas(self, solicitud) -> list[CategoriaResumenSchema]:
        return [
            CategoriaResumenSchema.model_validate(categoria)
            for categoria in solicitud.categorias
        ]

    def _validate_producto_y_servicio_categories(
        self,
        categoria_ids: list[int],
        db: Session,
    ) -> None:
        categorias = get_active_categories_by_ids(db, categoria_ids)
        sector_names = {
            (categoria.sector.nombre or "").strip().upper()
            for categoria in categorias
            if categoria.sector
        }
        has_productos = "PRODUCTOS" in sector_names
        has_servicios = "SERVICIOS" in sector_names

        if len(categoria_ids) < 2 or not (has_productos and has_servicios):
            raise ValueError(
                {
                    "code": "MIXED_REQUEST_CATEGORIES_REQUIRED",
                    "message": (
                        "Si tipo_solicitud es 'PRODUCTO_Y_SERVICIO', debes seleccionar al menos "
                        "una categoria de PRODUCTOS y una categoria de SERVICIOS relacionadas."
                    ),
                    "required": {
                        "tipo_solicitud": "PRODUCTO_Y_SERVICIO",
                        "categorias": ["PRODUCTOS", "SERVICIOS"],
                        "min_total_categoria_ids": 2,
                    },
                    "expected_example": {
                        "tipo_solicitud": "PRODUCTO_Y_SERVICIO",
                        "categoria_ids": [1, 11],
                    },
                }
            )

    def _resolve_tipo_from_categories(
        self,
        categoria_ids: list[int],
        categoria_otro: str | None,
        db: Session,
    ) -> TipoSolicitudEnum:
        categorias = get_active_categories_by_ids(db, categoria_ids)
        expected_ids = set(categoria_ids)
        found_ids = {c.id for c in categorias}
        missing = expected_ids - found_ids
        if missing:
            missing_list = ", ".join(str(x) for x in sorted(missing))
            raise ValueError(f"Las siguientes categorias no existen o estan inactivas: {missing_list}")

        sector_names = {
            (categoria.sector.nombre or "").strip().upper()
            for categoria in categorias
            if categoria.sector
        }

        has_productos = "PRODUCTOS" in sector_names
        has_servicios = "SERVICIOS" in sector_names
        has_otro_category = any(
            (categoria.nombre or "").strip().upper() == "OTRO"
            for categoria in categorias
        )

        categoria_otro_clean = (categoria_otro or "").strip()

        if has_otro_category:
            if not categoria_otro_clean:
                raise ValueError(
                    "Si seleccionas la categoria 'Otro', el campo categoria_otro es obligatorio"
                )
            return TipoSolicitudEnum.OTRO

        if categoria_otro_clean:
            raise ValueError(
                "Para usar categoria_otro debes seleccionar la categoria 'Otro'"
            )

        # Regla de negocio solicitada:
        # - Si hay mas de una categoria y al menos una de servicios: PRODUCTO_Y_SERVICIO
        # - Si no, derivar por sector.
        if has_productos and has_servicios:
            if len(categoria_ids) > 1:
                return TipoSolicitudEnum.PRODUCTO_Y_SERVICIO
            return TipoSolicitudEnum.SERVICIO

        if has_productos and not has_servicios:
            return TipoSolicitudEnum.PRODUCTO

        if has_servicios and not has_productos:
            return TipoSolicitudEnum.SERVICIO

        raise ValueError("No se pudo determinar el sector de las categorias seleccionadas")

    def _validate_requested_tipo(
        self,
        requested_tipo: TipoSolicitudEnum,
        categoria_ids: list[int],
        categoria_otro: str | None,
        db: Session,
    ) -> None:
        if requested_tipo == TipoSolicitudEnum.PRODUCTO_Y_SERVICIO:
            self._validate_producto_y_servicio_categories(categoria_ids, db)

        resolved_tipo = self._resolve_tipo_from_categories(
            categoria_ids,
            categoria_otro,
            db,
        )
        if requested_tipo != resolved_tipo:
            raise ValueError(
                f"tipo_solicitud '{requested_tipo.value}' no coincide con las categorias seleccionadas. "
                f"Tipo esperado: '{resolved_tipo.value}'"
            )

    def _to_solicitud_response(self, solicitud) -> SolicitudCreateResponse:
        return SolicitudCreateResponse(
            id=solicitud.id,
            cliente_id=solicitud.cliente_id,
            titulo=solicitud.titulo,
            descripcion=solicitud.descripcion,
            tipo_solicitud=solicitud.tipo_solicitud,
            imagen_id=solicitud.imagen_id,
            imagenes_ids=[i.id for i in solicitud.imagenes],
            categoria_id=solicitud.categoria_id,
            categoria_otro=solicitud.categoria_otro,
            categorias=self._build_categoria_schemas(solicitud),
            direccion_entrega=self._build_direccion_entrega_schema(solicitud),
            latitud=solicitud.latitud,
            longitud=solicitud.longitud,
            radio_busqueda_km=solicitud.radio_busqueda_km,
            fecha_expiracion=solicitud.fecha_expiracion,
            estado=solicitud.estado,
            created_at=solicitud.created_at,
            updated_at=solicitud.updated_at,
            fecha_cierre=solicitud.fecha_cierre,
        )

    def get_my_requests(
        self,
        db: Session,
        cliente_id: int,
        page: int = 1,
        limit: int = 10,
        estados: list[str] | None = None,
    ) -> PaginatedRequestsResponse:
        """
        Retrieve all requests created by a specific customer with pagination.

        Args:
            db: Database session
            cliente_id: ID of the customer
            page: Page number (1-based)
            limit: Number of items per page
            estados: Optional list of estados to filter by

        Returns:
            PaginatedRequestsResponse: Paginated list of customer's requests
        """

        solicitudes, total_count = get_requests_by_cliente_id(
            db, cliente_id, page, limit, estados=estados
        )

        items = []
        for solicitud in solicitudes:
            ofertas_count = (
                db.query(Oferta)
                .filter(
                    Oferta.solicitud_id == solicitud.id,
                    Oferta.estado.in_(ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD),
                )
                .count()
            )

            items.append(
                SolicitudListSchema(
                    id=solicitud.id,
                    titulo=solicitud.titulo,
                    descripcion=solicitud.descripcion,
                    tipo_solicitud=solicitud.tipo_solicitud,
                    imagen_id=solicitud.imagen_id,
                    imagenes_ids=[i.id for i in solicitud.imagenes],
                    categoria_id=solicitud.categoria_id,
                    categoria_otro=solicitud.categoria_otro,
                    categorias=self._build_categoria_schemas(solicitud),
                    direccion_entrega=self._build_direccion_entrega_schema(solicitud),
                    estado=solicitud.estado,
                    created_at=solicitud.created_at,
                    updated_at=solicitud.updated_at,
                    fecha_cierre=solicitud.fecha_cierre,
                    fecha_expiracion=solicitud.fecha_expiracion,
                    cantidad_ofertas=ofertas_count,
                )
            )

        total_pages = ceil(total_count / limit) if total_count > 0 else 0

        return PaginatedRequestsResponse(
            items=items,
            page=page,
            limit=limit,
            total=total_count,
            total_pages=total_pages,
        )

    def get_requests_for_provider(
        self,
        db: Session,
        proveedor_id: int,
        page: int = 1,
        limit: int = 10,
        exclude_mine: bool = False,
        estado: EstadoSolicitudEnum | None = None,
        tipo_solicitud: TipoSolicitudEnum | None = None,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
        solo_vigentes: bool = True,
        orden: str = "recientes",
    ) -> PaginatedRequestsResponse:
        """
        Retrieve requests for providers with advanced filters.

        Args:
            db: Database session
            proveedor_id: ID of the authenticated provider
            page: Page number (1-based)
            limit: Number of items per page
            exclude_mine: Exclude requests where provider already has an active offer
            estado: Filter by specific state (default: ACTIVO)
            tipo_solicitud: Filter by type (PRODUCTO or SERVICIO)
            fecha_desde: Requests created from this date
            fecha_hasta: Requests created until this date
            solo_vigentes: Exclude expired requests (default: True)
            orden: Ordering - "recientes", "antiguos", "por_vencer"

        Returns:
            PaginatedRequestsResponse: Paginated list of filtered requests
        """
        # Solicitudes que este proveedor ya descartó no deben volver a
        # aparecer en su listado de disponibles, sin importar exclude_mine.
        exclude_solicitud_ids: list[int] = get_dismissed_solicitud_ids(
            db, proveedor_id
        )
        if exclude_mine:
            ofertas_proveedor = (
                db.query(Oferta.solicitud_id)
                .filter(
                    Oferta.proveedor_id == proveedor_id,
                    Oferta.estado.in_(ESTADOS_OFERTA_BLOQUEAN_NUEVA),
                )
                .all()
            )
            exclude_solicitud_ids += [o.solicitud_id for o in ofertas_proveedor]

        solicitudes, total_count = get_filtered_requests(
            db=db,
            proveedor_id=proveedor_id,
            page=page,
            limit=limit,
            exclude_solicitud_ids=exclude_solicitud_ids,
            estado=estado,
            tipo_solicitud=tipo_solicitud,
            fecha_desde=fecha_desde,
            fecha_hasta=fecha_hasta,
            solo_vigentes=solo_vigentes,
            orden=orden,
        )

        items = []
        for solicitud in solicitudes:
            ofertas_count = (
                db.query(Oferta)
                .filter(
                    Oferta.solicitud_id == solicitud.id,
                    Oferta.estado.in_(ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD),
                )
                .count()
            )

            items.append(
                SolicitudListSchema(
                    id=solicitud.id,
                    titulo=solicitud.titulo,
                    descripcion=solicitud.descripcion,
                    tipo_solicitud=solicitud.tipo_solicitud,
                    imagen_id=solicitud.imagen_id,
                    imagenes_ids=[i.id for i in solicitud.imagenes],
                    categoria_id=solicitud.categoria_id,
                    categoria_otro=solicitud.categoria_otro,
                    categorias=self._build_categoria_schemas(solicitud),
                    direccion_entrega=self._build_direccion_entrega_schema(solicitud),
                    estado=solicitud.estado,
                    created_at=solicitud.created_at,
                    updated_at=solicitud.updated_at,
                    fecha_cierre=solicitud.fecha_cierre,
                    fecha_expiracion=solicitud.fecha_expiracion,
                    cantidad_ofertas=ofertas_count,
                )
            )

        total_pages = ceil(total_count / limit) if total_count > 0 else 0

        return PaginatedRequestsResponse(
            items=items,
            page=page,
            limit=limit,
            total=total_count,
            total_pages=total_pages,
        )

    def descartar_solicitud(
        self, db: Session, proveedor_id: int, solicitud_id: int
    ) -> SolicitudDescartadaSchema:
        """El proveedor descarta una solicitud sin ofertarla: deja de
        aparecer en su listado de disponibles, sin afectar a otros
        proveedores ni al estado real de la solicitud."""
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Solicitud no encontrada",
            )

        descarte = create_solicitud_descartada(db, proveedor_id, solicitud_id)
        return SolicitudDescartadaSchema.model_validate(descarte)

    def reclamar_solicitud(
        self, db: Session, solicitud_id: int, local_id: int, proveedor_id: int
    ) -> SolicitudReclamoSchema:
        """Bandeja compartida por red (Brecha 5, HU-2a): el primer local que
        abre el formulario de oferta reclama la solicitud por un TTL corto,
        para que otro local de la MISMA red no la oferte a la vez.

        El reclamo vive en `ReclamoSolicitud`, con UNIQUE(solicitud_id,
        proveedor_id): cada negocio tiene su propio cupo sobre el mismo
        pedido, así que dos negocios sin relación entre sí pueden reclamar y
        ofertar en paralelo sin pisarse -- antes (dos intentos previos, ver
        historial de este método) el reclamo vivía en una sola columna
        compartida por todo el marketplace (`Solicitud.reclamada_por_local_id`),
        así que el primer proveedor en reclamar bloqueaba a TODOS los demás,
        relacionados o no.

        `Solicitud.reclamada_por_local_id`/`reclamada_expira_en` NO se
        tocan acá -- siguen siendo de `traspaso_service.py` (cadena de
        escalamiento, Fase 4), que las reutiliza para bloquear un tercer
        local mientras un traspaso sigue PROPUESTO. Se leen (nunca se
        escriben) para seguir respetando esa prioridad cuando el traspaso
        apunta a otra sucursal de mi propia red.
        """
        now = datetime.now()
        expira_en = now + timedelta(minutes=15)

        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Solicitud no encontrada",
            )

        locales_de_mi_red_ids = {
            row[0]
            for row in db.query(LocalProveedor.id).filter(
                LocalProveedor.proveedor_id == proveedor_id
            )
        }

        # Un traspaso PROPUESTO hacia otra sucursal mía sigue teniendo
        # prioridad -- este mecanismo nuevo no lo reemplaza, solo deja de
        # bloquear entre negocios sin relación.
        traspaso_vigente = (
            solicitud.reclamada_por_local_id is not None
            and solicitud.reclamada_por_local_id != local_id
            and solicitud.reclamada_por_local_id in locales_de_mi_red_ids
            and solicitud.reclamada_expira_en is not None
            and solicitud.reclamada_expira_en >= now
        )
        if traspaso_vigente:
            nombre_local = (
                solicitud.reclamada_por.nombre_local
                if solicitud.reclamada_por is not None
                else None
            )
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"{nombre_local or 'Otro local de tu red'} ya está respondiendo este pedido",
            )

        # Atómico vía ON CONFLICT: si ya existe un reclamo mío (mismo
        # proveedor_id) de OTRO local sin vencer, la condición WHERE del
        # UPDATE falla y no se actualiza ni se retorna fila -- evita la
        # carrera entre dos locales de la misma red reclamando a la vez.
        stmt = (
            pg_insert(ReclamoSolicitud)
            .values(
                solicitud_id=solicitud_id,
                proveedor_id=proveedor_id,
                local_id=local_id,
                expira_en=expira_en,
            )
            .on_conflict_do_update(
                constraint="uq_reclamos_solicitud_proveedor",
                set_={
                    "local_id": local_id,
                    "expira_en": expira_en,
                    "updated_at": now,
                },
                where=or_(
                    ReclamoSolicitud.local_id == local_id,
                    ReclamoSolicitud.expira_en < now,
                ),
            )
            .returning(ReclamoSolicitud.local_id)
        )
        reclamado = db.execute(stmt).first()
        db.commit()

        if reclamado is None:
            existente = (
                db.query(ReclamoSolicitud)
                .filter(
                    ReclamoSolicitud.solicitud_id == solicitud_id,
                    ReclamoSolicitud.proveedor_id == proveedor_id,
                )
                .first()
            )
            nombre_local = (
                existente.local.nombre_local
                if existente is not None and existente.local is not None
                else None
            )
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"{nombre_local or 'Otro local de tu red'} ya está respondiendo este pedido",
            )

        return SolicitudReclamoSchema(
            solicitud_id=solicitud_id, local_id=local_id, expira_en=expira_en
        )

    def get_request_by_id(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
    ) -> SolicitudCreateResponse:
        """
        Retrieve a specific request by ID if owned by the cliente.

        Args:
            db: Database session
            cliente_id: ID of the authenticated customer
            solicitud_id: ID of the request to retrieve

        Returns:
            SolicitudCreateResponse: The request details

        Raises:
            ValueError: If solicitud not found
            PermissionError: If solicitud doesn't belong to cliente
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise ValueError("Solicitud no encontrada")
        if solicitud.cliente_id != cliente_id:
            raise PermissionError("No tienes permiso para ver esta solicitud")

        return self._to_solicitud_response(solicitud)

    def get_request_by_id_for_provider(
        self,
        db: Session,
        solicitud_id: int,
    ) -> SolicitudCreateResponse:
        """
        Retrieve a specific request by ID for providers.

        Providers can view any request regardless of ownership.

        Args:
            db: Database session
            solicitud_id: ID of the request to retrieve

        Returns:
            SolicitudCreateResponse: The request details

        Raises:
            ValueError: If solicitud not found
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise ValueError("Solicitud no encontrada")

        return self._to_solicitud_response(solicitud)

    # ~0.11 m: margen para el ida y vuelta Decimal → JSON → Decimal, no para
    # aceptar un punto distinto.
    _TOLERANCIA_MISMO_PUNTO = Decimal("0.000001")

    def _resolver_territorio(
        self,
        db: Session,
        solicitud,
        direccion_origen,
        background_tasks: BackgroundTasks | None,
    ) -> None:
        """Deja resuelto el cantón del pedido, sin gastar una llamada al
        geocoder si ya lo sabemos.

        Cuando el pedido se publica sobre el punto exacto de una dirección de
        la libreta que ya tiene su territorio resuelto, se hereda: la
        coordenada es la misma, así que la respuesta también.
        """
        if direccion_origen is not None and direccion_origen.canton_id is not None:
            mismo_punto = (
                direccion_origen.latitud is not None
                and direccion_origen.longitud is not None
                and abs(solicitud.latitud - direccion_origen.latitud)
                <= self._TOLERANCIA_MISMO_PUNTO
                and abs(solicitud.longitud - direccion_origen.longitud)
                <= self._TOLERANCIA_MISMO_PUNTO
            )
            if mismo_punto:
                solicitud.canton_id = direccion_origen.canton_id
                db.commit()
                return

        if background_tasks is not None:
            background_tasks.add_task(
                get_geo_reverse_service().completar_solicitud, solicitud.id
            )

    def _alcance_maximo(self, db: Session) -> Decimal:
        """Hasta dónde puede llegar un pedido una vez que el descubrimiento
        termina de ampliarlo."""
        return Decimal(
            str(
                get_valor(
                    db,
                    "descubrimiento_radio_maximo_km",
                    self._RADIO_MAXIMO_DEFECTO_KM,
                )
            )
        )

    def _verificar_cobertura(
        self,
        db: Session,
        *,
        categoria_ids: list[int],
        lat: Decimal,
        lon: Decimal,
        radio_km: Decimal,
    ) -> None:
        """Frena un pedido que no alcanzaría a ningún negocio.

        Ahora que el cliente marca el punto en el mapa puede dejarlo donde no
        opera nadie. Sin este aviso el pedido se publicaría, agotaría las
        ampliaciones automáticas de radio y expiraría días después sin que
        nadie lo hubiera visto -- y el cliente se enteraría entrando a la app.
        """
        if contar_proveedores_en_radio(db, categoria_ids, lat, lon, radio_km) > 0:
            return

        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail={
                "codigo": "SIN_COBERTURA_EN_RADIO",
                "mensaje": (
                    "Todavía no hay negocios de esta categoría cerca de la "
                    "ubicación que elegiste."
                ),
            },
        )

    @staticmethod
    def _categoria_ids_de(solicitud) -> set[int]:
        categoria_ids = {c.id for c in solicitud.categorias}
        if solicitud.categoria_id is not None:
            categoria_ids.add(solicitud.categoria_id)
        return categoria_ids

    def _retirar_ofertas_fuera_de_cobertura(
        self,
        db: Session,
        solicitud,
        background_tasks: BackgroundTasks | None,
    ) -> None:
        """Cancela las ofertas cuyo proveedor ya no alcanza el punto nuevo.

        Mover el pin deja ofertas hechas contra una ubicación que ya no
        existe: el proveedor cotizó precio y tiempo de entrega para ese punto
        y hoy ni siquiera podría crearla, porque ofertar valida el radio. La
        alternativa -- dejarlas vivas -- le ofrece al cliente entregas que el
        negocio no puede cumplir.

        Solo se miran las ACTIVO: mientras la solicitud está ACTIVO no puede
        haber ninguna adjudicada, porque elegir una la pasa a ACEPTADA y
        editar exige ACTIVO. El mismo predicado en SQL que usa el listado,
        no el haversine de Python, que redondea y discrepa en el borde.
        """
        ofertas = (
            db.query(Oferta)
            .filter(
                Oferta.solicitud_id == solicitud.id,
                Oferta.estado == EstadoOfertaEnum.ACTIVO,
            )
            .all()
        )

        retiradas = [
            oferta
            for oferta in ofertas
            if not proveedor_alcanza(
                db,
                oferta.proveedor_id,
                solicitud.latitud,
                solicitud.longitud,
                solicitud.radio_busqueda_km,
            )
        ]
        if not retiradas:
            return

        for oferta in retiradas:
            oferta.estado = EstadoOfertaEnum.CANCELADA
        db.commit()

        for oferta in retiradas:
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=oferta.solicitud.cliente_id if oferta.solicitud else None,
                proveedor_id=oferta.proveedor_id,
                evento="oferta_retirada",
                solicitud_id=solicitud.id,
                oferta_id=oferta.id,
                estado_oferta=oferta.estado.value,
            ))
            if background_tasks is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="offer_retracted_location_changed_notify",
                    args=(oferta.id,),
                    background_tasks=background_tasks,
                ))

    def _avisar_proveedores_en_vivo(
        self,
        db: Session,
        solicitud,
        evento: str,
        usuarios: list[int] | None = None,
    ) -> None:
        """Empuja el cambio a los proveedores que pueden ofertar este pedido.

        Solo a ellos: además de la categoría, ahora pesa la cercanía al punto
        que el cliente marcó en el mapa. Un negocio de otra provincia no
        puede atenderlo, así que tampoco debería enterarse.

        `usuarios` permite acotar todavía más el destino: al ampliar el radio
        solo se avisa a la franja que acaba de entrar, no a todo el círculo.
        """
        if usuarios is None:
            usuarios = usuarios_proveedores_en_radio(
                db,
                self._categoria_ids_de(solicitud),
                solicitud.latitud,
                solicitud.longitud,
                solicitud.radio_busqueda_km,
            )
        if not usuarios:
            return
        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=None,
            proveedor_id=None,
            evento=evento,
            solicitud_id=solicitud.id,
            usuario_ids=tuple(usuarios),
        ))

    def create_request(
        self,
        db: Session,
        cliente: Cliente,
        request_data: SolicitudCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse:
        """
        Create a new request with item list image for a customer.

        This method validates the input data, creates a new request record in the
        database with the base64 encoded image, and returns the created request data.

        Args:
            db: Database session
            cliente: Cliente object for the authenticated user
            request_data: Request creation schema containing description and base64 image

        Returns:
            SolicitudCreateResponse: Created request with all details

        Raises:
            ValueError: If the base64 image data is invalid or cliente is not found
        """
        fecha_expiracion = None
        if request_data.fecha_expiracion:
            try:
                fecha_expiracion = datetime.fromisoformat(request_data.fecha_expiracion)
            except ValueError:
                raise ValueError(
                    f"Invalid date format for fecha_expiracion: "
                    f"{request_data.fecha_expiracion}. Use ISO format (YYYY-MM-DD)."
                )
        else:
            dias = get_valor(db, "expiracion_solicitud_dias", 3)
            fecha_expiracion = datetime.now() + timedelta(days=dias)

        tipo_solicitud = request_data.tipo_solicitud
        self._validate_requested_tipo(
            requested_tipo=tipo_solicitud,
            categoria_ids=request_data.categoria_ids,
            categoria_otro=request_data.categoria_otro,
            db=db,
        )

        cliente_direccion_id = request_data.cliente_direccion_id
        direccion_origen = None
        if cliente_direccion_id is not None:
            direccion_origen = get_cliente_direccion_by_id(
                db,
                cliente_id=cliente.id,
                cliente_direccion_id=cliente_direccion_id,
            )
            if not direccion_origen:
                raise ValueError(
                    "La direccion registrada seleccionada no existe o no pertenece al cliente"
                )

        radio_km = request_data.radio_busqueda_km
        if radio_km is None:
            radio_km = Decimal(
                str(
                    get_valor(
                        db, "radio_busqueda_km", self._RADIO_BUSQUEDA_DEFECTO_KM
                    )
                )
            )

        if not request_data.confirmar_sin_cobertura:
            # Se mide contra el alcance final, no contra el radio inicial: la
            # pregunta es si alguien va a ver el pedido alguna vez, y el
            # descubrimiento lo lleva hasta el tope en minutos. Avisar "sin
            # negocios cerca" mirando solo los primeros kilómetros espantaría
            # al cliente de publicar un pedido que sí iba a llegar.
            self._verificar_cobertura(
                db,
                categoria_ids=request_data.categoria_ids,
                lat=request_data.latitud,
                lon=request_data.longitud,
                radio_km=max(radio_km, self._alcance_maximo(db)),
            )

        self._validar_cantidad_fotos(db, request_data.fotos_base64)

        solicitud = create_solicitud(
            db=db,
            cliente_id=cliente.id,
            titulo=_derivar_titulo(request_data.descripcion),
            descripcion=request_data.descripcion,
            fotos_base64=request_data.fotos_base64,
            latitud=request_data.latitud,
            longitud=request_data.longitud,
            tipo_solicitud=tipo_solicitud,
            categoria_ids=request_data.categoria_ids,
            categoria_otro=request_data.categoria_otro,
            radio_busqueda_km=radio_km,
            fecha_expiracion=fecha_expiracion,
            cliente_direccion_id=cliente_direccion_id,
            referencia_entrega=request_data.referencia_entrega,
            calle_principal=_texto_opcional(request_data.calle_principal),
            calle_secundaria=_texto_opcional(request_data.calle_secundaria),
            numero_casa=_texto_opcional(request_data.numero_casa),
        )

        self._avisar_proveedores_en_vivo(db, solicitud, "pedido_publicado")

        self._resolver_territorio(db, solicitud, direccion_origen, background_tasks)

        if background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="new_request_to_matching_providers_notify",
                args=(
                    solicitud.id,
                    solicitud.titulo or "",
                    self._categoria_ids_de(solicitud),
                ),
                background_tasks=background_tasks,
            ))

        return self._to_solicitud_response(solicitud)

    def update_request(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        *,
        descripcion: str | None = None,
        fotos_base64: list[str] | None = None,
        latitud: Decimal | None = None,
        longitud: Decimal | None = None,
        radio_busqueda_km: Decimal | None = None,
        fecha_expiracion_str: str | None = None,
        tipo_solicitud: TipoSolicitudEnum | None = None,
        categoria_ids: list[int] | None = None,
        categoria_otro: str | None = None,
        cliente_direccion_id: int | None = None,
        apply_cliente_direccion: bool = False,
        referencia_entrega: str | None = None,
        calle_principal: str | None = None,
        calle_secundaria: str | None = None,
        numero_casa: str | None = None,
        confirmar_sin_cobertura: bool = False,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse:
        """Update an existing solicitud owned by the given cliente.

        Validates ownership, parses optional expiration, applies partial updates,
        and returns the updated solicitud in the same response model for convenience.
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise ValueError("Solicitud no encontrada")
        if solicitud.cliente_id != cliente_id:
            raise PermissionError("No tienes permiso para modificar esta solicitud")
        # Mismo chequeo que _assert_solicitud_viva en offer_service.py: el
        # cierre automático de pedidos vencidos corre una sola vez por noche,
        # así que `estado` puede seguir en ACTIVO horas después de vencido.
        vencida = (
            solicitud.fecha_expiracion is not None
            and solicitud.fecha_expiracion <= datetime.now()
        )
        if solicitud.estado != EstadoSolicitudEnum.ACTIVO or vencida:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Solo se pueden editar solicitudes en estado ACTIVO",
            )

        fecha_expiracion = None
        if fecha_expiracion_str:
            try:
                fecha_expiracion = datetime.fromisoformat(fecha_expiracion_str)
            except ValueError:
                raise ValueError(
                    f"Formato de fecha inválido para fecha_expiracion: {fecha_expiracion_str}."
                )

        resolved_tipo_solicitud = None
        if categoria_ids is not None or categoria_otro is not None or tipo_solicitud is not None:
            effective_categoria_ids = categoria_ids
            if effective_categoria_ids is None:
                effective_categoria_ids = [c.id for c in solicitud.categorias]
                if not effective_categoria_ids and solicitud.categoria_id is not None:
                    effective_categoria_ids = [solicitud.categoria_id]

            effective_categoria_otro = (
                categoria_otro if categoria_otro is not None else solicitud.categoria_otro
            )

            inferred_tipo = self._resolve_tipo_from_categories(
                effective_categoria_ids,
                effective_categoria_otro,
                db,
            )

            if tipo_solicitud is not None:
                self._validate_requested_tipo(
                    requested_tipo=tipo_solicitud,
                    categoria_ids=effective_categoria_ids,
                    categoria_otro=effective_categoria_otro,
                    db=db,
                )

            resolved_tipo_solicitud = tipo_solicitud or inferred_tipo

        if apply_cliente_direccion and cliente_direccion_id is not None:
            direccion = get_cliente_direccion_by_id(
                db,
                cliente_id=cliente_id,
                cliente_direccion_id=cliente_direccion_id,
            )
            if not direccion:
                raise ValueError(
                    "La direccion registrada seleccionada no existe o no pertenece al cliente"
                )

        # HU-3: mover el pedido a una zona sin cobertura (o cambiarle la
        # categoría a una que nadie atiende cerca) debe avisar igual que
        # publicarlo -- si no, el pedido agota sus ampliaciones automáticas
        # y expira sin que nadie lo haya visto, y el cliente se entera recién
        # cuando expira. Foto/descripción no disparan esta consulta extra.
        categoria_changed = (
            categoria_ids is not None
            and set(categoria_ids) != self._categoria_ids_de(solicitud)
        )
        location_changed = (
            latitud is not None and latitud != solicitud.latitud
        ) or (longitud is not None and longitud != solicitud.longitud)

        if (location_changed or categoria_changed) and not confirmar_sin_cobertura:
            radio_efectivo = (
                radio_busqueda_km
                if radio_busqueda_km is not None
                else solicitud.radio_busqueda_km
            )
            self._verificar_cobertura(
                db,
                categoria_ids=list(
                    categoria_ids
                    if categoria_ids is not None
                    else self._categoria_ids_de(solicitud)
                ),
                lat=latitud if latitud is not None else solicitud.latitud,
                lon=longitud if longitud is not None else solicitud.longitud,
                radio_km=max(radio_efectivo, self._alcance_maximo(db)),
            )

        if fotos_base64 is not None:
            self._validar_cantidad_fotos(db, fotos_base64)

        # Solo se recalcula si esta actualización trae una descripción
        # nueva -- si el cliente solo mueve la ubicación o cambia fotos,
        # el título ya calculado antes se deja intacto.
        titulo = _derivar_titulo(descripcion) if descripcion is not None else None

        solicitud = update_solicitud(
            db=db,
            solicitud=solicitud,
            titulo=titulo,
            descripcion=descripcion,
            fotos_base64=fotos_base64,
            latitud=latitud,
            longitud=longitud,
            radio_busqueda_km=radio_busqueda_km,
            fecha_expiracion=fecha_expiracion,
            tipo_solicitud=resolved_tipo_solicitud,
            categoria_ids=categoria_ids,
            categoria_otro=categoria_otro,
            cliente_direccion_id=cliente_direccion_id,
            apply_cliente_direccion=apply_cliente_direccion,
            referencia_entrega=referencia_entrega,
            calle_principal=_texto_opcional(calle_principal),
            calle_secundaria=_texto_opcional(calle_secundaria),
            numero_casa=_texto_opcional(numero_casa),
        )

        if location_changed:
            self._retirar_ofertas_fuera_de_cobertura(db, solicitud, background_tasks)

        self._avisar_proveedores_en_vivo(db, solicitud, "pedido_actualizado_cliente")

        if background_tasks is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="request_updated_to_providers_notify",
                args=(solicitud.id, solicitud.titulo or ""),
                background_tasks=background_tasks,
            ))
            if longitud is not None:
                background_tasks.add_task(
                    get_geo_reverse_service().completar_solicitud, solicitud.id
                )

        # Notificar en los chats activos de la solicitud (best-effort, thread-safe)
        from tdservice.app.services.chat_service import (
            ChatService as _ChatService,
        )
        from tdservice.app.services.chat_service import (
            _schedule_notify,
        )
        _schedule_notify(_ChatService().notify_solicitud_actualizada(solicitud.id, cliente_id))

        return self._to_solicitud_response(solicitud)

    def delete_request(self, db: Session, cliente_id: int, solicitud_id: int) -> None:
        """Hard-delete a solicitud by removing it completely if owned by cliente.

        Solo se permite en estado ACTIVO: una vez aceptada una oferta existe
        una cadena real oferta -> orden -> transacción -> entrega (y una
        conversación de chat) enlazada a esta solicitud. El delete en
        cascada de abajo borra la oferta y el registro "orden" sin
        distinguir si ya hay un pago validado o una entrega completada —
        eso pondría en NULL el orden_id de una transacción real (FK
        ON DELETE SET NULL) y borraría en cascada la conversación de chat
        asociada (ON DELETE CASCADE), perdiendo el historial de un pedido
        ya pagado/entregado.
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise ValueError("Solicitud no encontrada")
        if solicitud.cliente_id != cliente_id:
            raise PermissionError("No tienes permiso para eliminar esta solicitud")
        if solicitud.estado != EstadoSolicitudEnum.ACTIVO:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Solo se pueden eliminar solicitudes en estado ACTIVO",
            )
        delete_solicitud(db, solicitud)

    def get_offer_detail(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        oferta_id: int,
    ) -> OfertaOrdenadaSchema:
        """
        Obtiene el detalle de una oferta específica de una solicitud del cliente.
        Funciona para cualquier estado de la oferta (activa, aceptada, completada, etc.)
        para permitir la navegación desde notificaciones históricas.
        """
        from tdservice.app.repository.offer_repository import get_offer_by_id

        oferta = get_offer_by_id(db, oferta_id)
        if not oferta or oferta.solicitud_id != solicitud_id:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Oferta no encontrada"
            )
        if oferta.solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para ver esta oferta",
            )

        from tdservice.app.models.Cliente import Cliente
        from tdservice.app.models.enums import NivelRegistroClienteEnum
        from tdservice.app.repository.calificacion_repository import (
            get_promedios_by_evaluados,
        )

        ratings = (
            get_promedios_by_evaluados(db, [oferta.proveedor.usuario_id])
            if oferta.proveedor
            else {}
        )
        # Mismo criterio que la lista de ofertas: Nivel 0 / Nivel 1 no
        # aprobado ve el detalle, pero no el precio.
        cliente = db.query(Cliente).filter(Cliente.id == cliente_id).first()
        precio_visible = bool(
            cliente and cliente.nivel_registro == NivelRegistroClienteEnum.N1_APROBADO
        )
        return OfferService().build_oferta_ordenada_schema(
            oferta, ratings=ratings, precio_visible=precio_visible
        )

    def accept_offer(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        oferta_id: int,
        accept_data: OfertaAcceptRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaOrdenadaSchema:
        """
        Acepta una oferta específica de una solicitud.

        La operación es atómica y realiza lo siguiente:
        1. Marca la oferta seleccionada como ACEPTADA
        2. Marca la solicitud como ACEPTADA
        3. Marca las demás ofertas de la solicitud como INACTIVAS

        Args:
            db: Database session
            cliente_id: ID of the authenticated customer
            solicitud_id: ID of the request
            oferta_id: ID of the offer to accept

        Returns:
            OfertaOrdenadaSchema: The accepted offer details

        Raises:
            HTTPException:
                - 404: Si la solicitud u oferta no existe
                - 403: Si no tiene permisos para modificar la solicitud
                - 400: Si la oferta no está activa
                - 500: Error interno al procesar la transacción
        """
        from datetime import datetime

        # Bloquea la fila: si la misma cuenta de cliente acepta dos ofertas
        # a la vez desde dos dispositivos, la segunda espera acá y al
        # obtener el lock ve la solicitud ya ACEPTADA por la primera, en vez
        # de que ambas pasen el chequeo de estado antes de que cualquiera
        # confirme (lo que dejaba dos ofertas RESERVADA a la vez).
        solicitud = get_solicitud_by_id_for_update(db, solicitud_id)
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Solicitud no encontrada"
            )
        if solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para modificar esta solicitud",
            )

        # Cerrar/expirar una solicitud (close_request, close_expired_requests)
        # no toca las ofertas que ya tenía -- sin este chequeo, una oferta
        # ACTIVO huérfana sobre un pedido ya CANCELADA/EXPIRADA se podía
        # seguir "aceptando" y resucitaba el pedido.
        vencida = (
            solicitud.fecha_expiracion is not None
            and solicitud.fecha_expiracion <= datetime.now()
        )
        if solicitud.estado != EstadoSolicitudEnum.ACTIVO or vencida:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Este pedido ya no admite ofertas",
            )

        oferta = (
            db.query(Oferta)
            .filter(Oferta.id == oferta_id, Oferta.solicitud_id == solicitud_id)
            .first()
        )

        if not oferta:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Oferta no encontrada"
            )

        if oferta.estado != EstadoOfertaEnum.ACTIVO:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La oferta no está activa",
            )

        if (
            accept_data.tipo_entrega == TipoEntregaOfertaEnum.RETIRO_TIENDA
            and not oferta.ofrece_retiro_tienda
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La oferta no ofrece retiro en tienda",
            )

        if (
            accept_data.tipo_entrega == TipoEntregaOfertaEnum.ENVIO_DOMICILIO
            and not oferta.ofrece_envio_domicilio
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La oferta no ofrece envío a domicilio",
            )

        if accept_data.tipo_entrega == TipoEntregaOfertaEnum.ENVIO_DOMICILIO:
            if not solicitud.cliente_direccion_id or not solicitud.cliente_direccion:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail="Para envío a domicilio, la solicitud debe tener una dirección de entrega registrada",
                )
            if solicitud.cliente_direccion.cliente_id != cliente_id:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="No tienes permiso para usar esta dirección",
                )

        try:
            # Transacción atómica
            # La reserva arranca esperando al proveedor, no al pago: el
            # cliente no puede pagar algo que el negocio todavía no aceptó
            # atender.
            oferta.estado = EstadoOfertaEnum.RESERVADA
            oferta.fecha_aceptacion = datetime.now(UTC).replace(tzinfo=None)
            oferta.fecha_vencimiento_confirmacion = (
                self._calcular_vencimiento_confirmacion(db)
            )
            oferta.fecha_vencimiento_reserva = None
            oferta.recordatorio_pago_enviado = False
            oferta.tipo_entrega_seleccionado = accept_data.tipo_entrega

            if accept_data.tipo_entrega == TipoEntregaOfertaEnum.RETIRO_TIENDA:
                oferta.recargo_entrega_seleccionado = Decimal("0.0000")
                oferta.tiempo_entrega_seleccionado_minutos = None
            else:
                oferta.recargo_entrega_seleccionado = (
                    oferta.costo_envio_domicilio or Decimal("0.0000")
                )
                oferta.tiempo_entrega_seleccionado_minutos = (
                    oferta.tiempo_envio_domicilio_minutos
                )

            oferta.total_final = OfferService()._money(
                Decimal(str(oferta.total))
                + Decimal(str(oferta.recargo_entrega_seleccionado))
            )

            solicitud.estado = EstadoSolicitudEnum.ACEPTADA

            # Congeladas, no descartadas: si la reserva se libera vuelven a
            # ACTIVO y el cliente no se queda sin ninguna opción. Solo mueren
            # (INACTIVO) cuando el pago se verifica.
            db.query(Oferta).filter(
                Oferta.solicitud_id == solicitud_id,
                Oferta.id != oferta_id,
                Oferta.estado == EstadoOfertaEnum.ACTIVO,
            ).update({"estado": EstadoOfertaEnum.EN_ESPERA})

            # El proveedor que acepta pedidos automáticamente no tiene nada
            # que confirmar: el reloj pasa directo al de pago y el cliente no
            # espera a nadie.
            if oferta.proveedor is not None and oferta.proveedor.acepta_pedidos_automaticamente:
                self._marcar_confirmada(db, oferta)

            db.commit()
            db.refresh(oferta)

            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=solicitud.cliente_id,
                proveedor_id=oferta.proveedor_id,
                evento="reserva_creada",
                solicitud_id=solicitud_id,
                oferta_id=oferta.id,
                estado_oferta=oferta.estado.value,
            ))

            # Bloquear conversaciones competidoras (dejar activa la de la oferta aceptada)
            try:
                _ChatService().bloquear_por_aceptacion(
                    db,
                    solicitud_id,
                    oferta_id,
                    cliente_id=solicitud.cliente_id,
                    proveedor_id=oferta.proveedor_id,
                )
            except Exception:
                pass  # No interrumpir el flujo principal

            if background_tasks is not None:
                total_final = oferta.total_final
                monto_notificado = total_final if total_final is not None else oferta.total
                notify_total = f"{float(monto_notificado):.2f}"
                event_bus.publish(NotificationDispatchEvent(
                    method="offer_accepted_to_provider_notify",
                    args=(
                        oferta.id,
                        oferta.proveedor_id,
                        oferta.solicitud_id,
                        notify_total,
                    ),
                    background_tasks=background_tasks,
                ))
                # Si quedó pendiente de confirmar, el proveedor necesita saber
                # que hay un reloj corriendo, no solo que le aceptaron.
                if oferta.estado == EstadoOfertaEnum.RESERVADA:
                    event_bus.publish(NotificationDispatchEvent(
                        method="order_awaiting_provider_notify",
                        args=(
                            oferta.id,
                            oferta.solicitud_id,
                            oferta.proveedor_id,
                            int(
                                get_valor(
                                    db,
                                    "reserva_sla_confirmacion_minutos",
                                    self._SLA_CONFIRMACION_DEFECTO_MINUTOS,
                                )
                            ),
                        ),
                        schedule_as_background_task=True,
                        background_tasks=background_tasks,
                    ))

            ofertas_response = OfferService().get_offers_for_request_ordered(
                db=db,
                solicitud_id=solicitud_id,
                cliente_id=cliente_id,
            )

            for oferta_ordenada in ofertas_response.ofertas:
                if oferta_ordenada.id == oferta_id:
                    return oferta_ordenada

            # Si no se encuentra la oferta en la respuesta ordenada, crear el schema
            return OfferService().build_oferta_ordenada_schema(oferta)

        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error al aceptar la oferta: {e!s}",
            )

    def reject_offer(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        oferta_id: int,
    ) -> OfertaOrdenadaSchema:
        """
        Rechaza una oferta activa de una solicitud propia del cliente.

        A diferencia de INACTIVO (efecto colateral automático al aceptar
        otra oferta de la misma solicitud), este es un rechazo explícito
        del cliente sobre una oferta puntual; la solicitud sigue ACTIVO y
        el cliente puede seguir recibiendo/aceptando otras ofertas.

        Args:
            db: Database session
            cliente_id: ID of the authenticated customer
            solicitud_id: ID of the request
            oferta_id: ID of the offer to reject

        Returns:
            OfertaOrdenadaSchema: The rejected offer details

        Raises:
            HTTPException:
                - 404: Si la solicitud u oferta no existe
                - 403: Si no tiene permisos para modificar la solicitud
                - 400: Si la oferta no está activa
                - 500: Error interno al procesar la transacción
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Solicitud no encontrada"
            )
        if solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para modificar esta solicitud",
            )

        oferta = (
            db.query(Oferta)
            .filter(Oferta.id == oferta_id, Oferta.solicitud_id == solicitud_id)
            .first()
        )

        if not oferta:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Oferta no encontrada"
            )

        if oferta.estado != EstadoOfertaEnum.ACTIVO:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La oferta no está activa",
            )

        try:
            oferta.estado = EstadoOfertaEnum.RECHAZADA
            db.commit()
            db.refresh(oferta)

            return OfferService().build_oferta_ordenada_schema(oferta)
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error al rechazar la oferta: {e!s}",
            )

    def close_request(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
    ) -> SolicitudCreateResponse:
        """
        Cancela una solicitud manualmente por parte del cliente creador,
        antes de que se haya aceptado ninguna oferta.

        Solo se permite cancelar cuando la solicitud está en estado ACTIVO.
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Solicitud no encontrada"
            )
        if solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para cancelar esta solicitud",
            )
        if solicitud.estado != EstadoSolicitudEnum.ACTIVO:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Solo se pueden cancelar solicitudes en estado ACTIVO",
            )

        now = datetime.now()
        solicitud.estado = EstadoSolicitudEnum.CANCELADA
        solicitud.fecha_cierre = now
        solicitud.updated_at = now

        # Sin esto, una oferta ACTIVO quedaba huérfana sobre un pedido ya
        # cerrado -- seguía apareciendo como "disponible" y accept_offer
        # podía "aceptarla", resucitando un pedido cancelado. Se leen los ids
        # ANTES del bulk-update porque éste no puede devolverlos.
        ofertas_canceladas_ids = [
            row[0]
            for row in db.query(Oferta.id)
            .filter(
                Oferta.solicitud_id == solicitud_id,
                Oferta.estado == EstadoOfertaEnum.ACTIVO,
            )
            .all()
        ]
        if ofertas_canceladas_ids:
            db.query(Oferta).filter(Oferta.id.in_(ofertas_canceladas_ids)).update(
                {"estado": EstadoOfertaEnum.CANCELADA, "updated_at": now},
                synchronize_session=False,
            )

        db.add(solicitud)
        db.commit()
        db.refresh(solicitud)

        for oferta_id in ofertas_canceladas_ids:
            event_bus.publish(NotificationDispatchEvent(
                method="_task_offer_cancelled_request_closed_to_provider",
                args=(oferta_id,),
                needs_background_tasks=False,
            ))

        try:
            _ChatService().bloquear_por_cierre(db, solicitud_id)
        except Exception:
            pass  # No interrumpir el flujo principal

        return SolicitudCreateResponse(
            id=solicitud.id,
            cliente_id=solicitud.cliente_id,
            titulo=solicitud.titulo,
            descripcion=solicitud.descripcion,
            tipo_solicitud=solicitud.tipo_solicitud,
            imagen_id=solicitud.imagen_id,
            imagenes_ids=[i.id for i in solicitud.imagenes],
            direccion_entrega=self._build_direccion_entrega_schema(solicitud),
            latitud=solicitud.latitud,
            longitud=solicitud.longitud,
            radio_busqueda_km=solicitud.radio_busqueda_km,
            fecha_expiracion=solicitud.fecha_expiracion,
            estado=solicitud.estado,
            created_at=solicitud.created_at,
            updated_at=solicitud.updated_at,
            fecha_cierre=solicitud.fecha_cierre,
        )

    # ── Descubrimiento ──────────────────────────────────────────────────

    # Fallbacks por si la fila no está en parametros_sistema. El valor que
    # manda es siempre el de la tabla, editable desde el panel de admin.
    # HU-5: _RADIO_BUSQUEDA_DEFECTO_KM ya no se define acá suelto -- reusa la
    # misma constante que el modelo y el repositorio, para que los tres
    # coincidan por diseño y no por casualidad.
    _RADIO_BUSQUEDA_DEFECTO_KM = RADIO_BUSQUEDA_DEFECTO_KM
    _AMPLIACION_RADIO_DEFECTO_KM = 5
    _MINUTOS_SIN_OFERTAS_DEFECTO = 2
    _RADIO_MAXIMO_DEFECTO_KM = 15

    def ampliar_radio_sin_ofertas(self, db: Session) -> int:
        """Amplía el radio de los pedidos que siguen sin una sola oferta y
        avisa a los negocios que recién entran.

        El pedido arranca en el radio más chico y se abre de a escalones hasta
        el tope: el negocio de la cuadra tiene la primera oportunidad, y si no
        la toma la búsqueda se va ensanchando sola en vez de dejar al cliente
        esperando a que expire.

        Al llegar al tope, la solicitud sigue re-chequeándose (al mismo
        ritmo, sin ampliar más el radio): un negocio que se registra o activa
        después de eso todavía puede entrar en la franja de avisados,
        mientras la solicitud siga ACTIVA y sin ofertas.
        """
        km = Decimal(
            str(
                get_valor(
                    db,
                    "descubrimiento_ampliacion_radio_km",
                    self._AMPLIACION_RADIO_DEFECTO_KM,
                )
            )
        )
        tope = Decimal(
            str(
                get_valor(
                    db,
                    "descubrimiento_radio_maximo_km",
                    self._RADIO_MAXIMO_DEFECTO_KM,
                )
            )
        )
        minutos = int(
            get_valor(
                db,
                "descubrimiento_minutos_sin_ofertas",
                self._MINUTOS_SIN_OFERTAS_DEFECTO,
            )
        )
        limite = datetime.now() - timedelta(minutes=minutos)

        # Sin el tope en el filtro: una solicitud que ya llegó a su radio
        # máximo debe seguir revisándose (al mismo ritmo que la ampliación)
        # por si un negocio se registra o activa DESPUÉS de eso. Antes,
        # `radio_busqueda_km < tope` la sacaba del barrido para siempre en
        # cuanto tocaba el máximo, y ese negocio nunca se enteraba aunque la
        # solicitud siguiera ACTIVA y sin ofertas (ver caso solicitud 27).
        candidatas = (
            db.query(Solicitud)
            .outerjoin(Oferta, Oferta.solicitud_id == Solicitud.id)
            .filter(
                Solicitud.estado == EstadoSolicitudEnum.ACTIVO,
                Solicitud.updated_at <= limite,
                Oferta.id.is_(None),
            )
            .all()
        )

        ampliadas = []
        for solicitud in candidatas:
            anterior = Decimal(str(solicitud.radio_busqueda_km or 0))
            en_tope = anterior >= tope
            nuevo = anterior if en_tope else min(anterior + km, tope)

            categoria_ids = self._categoria_ids_de(solicitud)
            # HU-10: la franja son los que están dentro del radio nuevo y
            # todavía no recibieron el aviso de este pedido. Antes se restaba
            # "los que están dentro del radio viejo", calculado recién en este
            # momento: quien tenía la recepción apagada al publicarse quedaba
            # marcado como alcanzado para siempre por pura geometría, aunque
            # nunca le hubiera sonado.
            ya_avisados = usuarios_ya_avisados(db, solicitud.id)
            franja = [
                usuario_id
                for usuario_id in usuarios_proveedores_en_radio(
                    db,
                    categoria_ids,
                    solicitud.latitud,
                    solicitud.longitud,
                    nuevo,
                )
                if usuario_id not in ya_avisados
            ]

            try:
                if en_tope:
                    # Ya está en el máximo: no hay radio que ampliar, pero se
                    # toca `updated_at` a mano para que vuelva a re-chequearse
                    # recién en `minutos` más -- sin esto ningún campo cambia,
                    # el ORM no dispara el onupdate, y quedaría reprocesándose
                    # en cada corrida del job para siempre (o, si se la
                    # excluyera en vez de tocarla, jamás se volvería a mirar).
                    solicitud.updated_at = datetime.now()
                else:
                    solicitud.radio_busqueda_km = nuevo
                    solicitud.radio_ampliado_veces += 1
                db.commit()
                ampliadas.append(
                    (solicitud.id, solicitud.titulo or "", categoria_ids, franja)
                )
            except Exception:
                db.rollback()
                logger.warning(
                    "ampliar_radio_sin_ofertas: falló la solicitud %s",
                    solicitud.id,
                    exc_info=True,
                )

        for solicitud_id, titulo, categoria_ids, franja in ampliadas:
            if not franja:
                continue
            solicitud = get_solicitud_by_id(db, solicitud_id)
            if solicitud is None:
                continue
            self._avisar_proveedores_en_vivo(
                db, solicitud, "pedido_radio_ampliado", usuarios=franja
            )

            # El nombre anterior (_task_new_request_to_matching_providers) no
            # existe en NotificationService: la ampliación reventaba con
            # AttributeError en la primera iteración.
            event_bus.publish(NotificationDispatchEvent(
                method="_task_new_request_to_providers",
                args=(solicitud_id, titulo, categoria_ids, franja),
                needs_background_tasks=False,
            ))

        return len(ampliadas)

    def republicar_solicitud(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse:
        """Revive un pedido que expiró o que el cliente canceló.

        Reusa la misma solicitud en vez de obligarlo a rearmarla desde cero:
        la foto, las categorías y la dirección siguen siendo válidas, lo único
        vencido era el plazo.
        """
        solicitud = get_solicitud_by_id(db, solicitud_id)
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Solicitud no encontrada"
            )
        if solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para republicar esta solicitud",
            )
        if solicitud.estado not in (
            EstadoSolicitudEnum.EXPIRADA,
            EstadoSolicitudEnum.CANCELADA,
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Solo se pueden republicar pedidos expirados o cancelados",
            )

        # Un pedido viejo pudo perder sus fotos con la limpieza de retención.
        # Republicarlo lo devolvería a ACTIVO sin ninguna, que es un pedido
        # que el formulario ni siquiera deja crear.
        if not solicitud.imagenes:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=(
                    "Este pedido ya no conserva sus fotos. Crea uno nuevo con "
                    "las fotos de lo que quieres pedir."
                ),
            )

        dias = get_valor(db, "expiracion_solicitud_dias", 3)
        solicitud.estado = EstadoSolicitudEnum.ACTIVO
        solicitud.fecha_expiracion = datetime.now() + timedelta(days=dias)
        solicitud.fecha_cierre = None
        # El radio vuelve a su punto de partida: si se amplió buscando ofertas
        # que no llegaron, arrastrar esa ampliación al nuevo intento sesgaría
        # la búsqueda desde el principio. Con la ampliación en minutos esto
        # dejó de ser un detalle: todo pedido llega al tope en media hora, así
        # que sin este reset ningún republicado volvería a empezar cerca.
        #
        # HU-9: el punto de partida es el del pedido, no el del sistema. Uno
        # publicado con 25 km volvía con 5 y, con el tope en 15, ya no podía
        # recuperarlos nunca. El parámetro solo gobierna cuando no consta
        # (pedidos anteriores a la migración 082).
        solicitud.radio_ampliado_veces = 0
        solicitud.radio_busqueda_km = solicitud.radio_busqueda_inicial_km or Decimal(
            str(get_valor(db, "radio_busqueda_km", self._RADIO_BUSQUEDA_DEFECTO_KM))
        )
        # HU-10: la vuelta nueva tiene que poder avisarle a los mismos
        # negocios; con el historial intacto no le sonaría a nadie.
        limpiar_proveedores_avisados(db, solicitud.id)
        db.add(solicitud)
        db.commit()
        db.refresh(solicitud)

        self._avisar_proveedores_en_vivo(db, solicitud, "pedido_republicado")

        if background_tasks is not None:
            categoria_ids = {c.id for c in solicitud.categorias}
            if solicitud.categoria_id is not None:
                categoria_ids.add(solicitud.categoria_id)
            event_bus.publish(NotificationDispatchEvent(
                method="new_request_to_matching_providers_notify",
                args=(solicitud.id, solicitud.titulo or "", categoria_ids),
                background_tasks=background_tasks,
            ))

        return self._to_solicitud_response(solicitud)

    def close_expired_requests(self, db: Session) -> int:
        """
        Ejecuta el cierre automático de solicitudes expiradas.
        Bloquea los chats asociados a cada solicitud cerrada.

        Retorna el número de solicitudes cerradas.
        """
        from tdservice.app.services.chat_service import ChatService as _ChatService
        expired_ids = close_expired_requests_repo(db)
        chat_service = _ChatService()

        # Antes expiraba en silencio: el cliente se enteraba entrando a la app
        # y encontrando su pedido vencido.
        #
        # Cada solicitud se procesa en su propio try/except (igual que el
        # resto de jobs de este archivo): sin esto, si una fallaba a mitad
        # de camino (un event_bus.publish que revienta, un commit que choca)
        # la excepción cortaba el for entero -- las solicitudes siguientes
        # quedaban EXPIRADA en BD (ya lo hizo close_expired_requests_repo
        # arriba, en un solo UPDATE) pero sin notificación al cliente, sin
        # cancelar sus ofertas ACTIVO huérfanas, y sin bloquear su chat (el
        # segundo for, más abajo). Como ya no están ACTIVO, el job nunca las
        # vuelve a recoger: quedaban huérfanas para siempre.
        for solicitud_id in expired_ids:
            try:
                solicitud = get_solicitud_by_id(db, solicitud_id)
                if solicitud is None:
                    continue
                sin_ofertas = (
                    db.query(Oferta).filter(Oferta.solicitud_id == solicitud_id).first()
                    is None
                )
                event_bus.publish(PedidoActualizadoEvent(
                    db=db,
                    cliente_id=solicitud.cliente_id,
                    proveedor_id=None,
                    evento="pedido_expirado",
                    solicitud_id=solicitud_id,
                ))
                event_bus.publish(NotificationDispatchEvent(
                    method="request_expired_to_client_notify",
                    args=(
                        solicitud.cliente_id,
                        solicitud_id,
                        solicitud.titulo or "",
                        sin_ofertas,
                    ),
                    needs_background_tasks=False,
                ))

                # Igual que en close_request: una oferta ACTIVO huérfana sobre
                # un pedido ya EXPIRADA quedaba "aceptable" para siempre.
                ofertas_canceladas_ids = [
                    row[0]
                    for row in db.query(Oferta.id)
                    .filter(
                        Oferta.solicitud_id == solicitud_id,
                        Oferta.estado == EstadoOfertaEnum.ACTIVO,
                    )
                    .all()
                ]
                if ofertas_canceladas_ids:
                    db.query(Oferta).filter(
                        Oferta.id.in_(ofertas_canceladas_ids)
                    ).update(
                        {"estado": EstadoOfertaEnum.CANCELADA, "updated_at": datetime.now()},
                        synchronize_session=False,
                    )
                    db.commit()
                    for oferta_id in ofertas_canceladas_ids:
                        event_bus.publish(NotificationDispatchEvent(
                            method="_task_offer_cancelled_request_closed_to_provider",
                            args=(oferta_id,),
                            needs_background_tasks=False,
                        ))
            except Exception:
                db.rollback()
                logger.warning(
                    "close_expired_requests: no se pudo procesar la solicitud %s",
                    solicitud_id,
                    exc_info=True,
                )

        for solicitud_id in expired_ids:
            try:
                chat_service.bloquear_por_cierre(db, solicitud_id)
            except Exception:
                logger.warning(
                    "close_expired_requests: no se pudo bloquear el chat de la solicitud %s",
                    solicitud_id,
                    exc_info=True,
                )
        return len(expired_ids)

    # La Solicitud no tiene un estado propio equivalente a EN_PROCESO (ese es
    # solo del ciclo de vida de la Oferta, dura lo que tarda en validarse el
    # pago) — pero sí necesita reflejar cuando la oferta llega a un estado
    # terminal: sin esto, un pedido se quedaba pegado en ACEPTADA para
    # siempre incluso después de entregado o cancelado por una disputa, y el
    # filtro "Completados" de Mis Pedidos nunca encontraba nada (consultaba
    # CERRADO, un estado que nunca se llegaba a asignar).
    _OFERTA_A_SOLICITUD_ESTADO: ClassVar[dict[EstadoOfertaEnum, EstadoSolicitudEnum]] = {
        EstadoOfertaEnum.RESERVADA: EstadoSolicitudEnum.ACEPTADA,
        EstadoOfertaEnum.ACEPTADA: EstadoSolicitudEnum.ACEPTADA,
        EstadoOfertaEnum.COMPLETADA: EstadoSolicitudEnum.CERRADO,
        EstadoOfertaEnum.CANCELADA: EstadoSolicitudEnum.CANCELADA,
    }

    _VENTANA_PAGO_DEFECTO_MINUTOS = 60

    def _calcular_vencimiento_reserva(self, db: Session) -> datetime:
        minutos = get_valor(
            db, "reserva_ventana_pago_minutos", self._VENTANA_PAGO_DEFECTO_MINUTOS
        )
        return datetime.now() + timedelta(minutes=int(minutos))

    _SLA_CONFIRMACION_DEFECTO_MINUTOS = 15

    def _calcular_vencimiento_confirmacion(self, db: Session) -> datetime:
        minutos = get_valor(
            db,
            "reserva_sla_confirmacion_minutos",
            self._SLA_CONFIRMACION_DEFECTO_MINUTOS,
        )
        return datetime.now() + timedelta(minutes=int(minutos))

    def _marcar_confirmada(self, db: Session, oferta: Oferta) -> None:
        """Pasa la reserva de 'esperando al proveedor' a 'esperando el pago':
        apaga el reloj de confirmación y arranca el de la ventana de pago.
        No hace commit — el caller controla la transacción."""
        oferta.estado = EstadoOfertaEnum.ACEPTADA
        oferta.fecha_vencimiento_confirmacion = None
        oferta.fecha_vencimiento_reserva = self._calcular_vencimiento_reserva(db)
        oferta.recordatorio_pago_enviado = False

    def confirmar_pedido(
        self, db: Session, oferta_id: int, proveedor_id: int
    ) -> Oferta:
        """El proveedor acepta atender el pedido que le reservaron."""
        from tdservice.app.repository.offer_repository import (
            get_offer_by_id_for_update,
        )

        # FOR UPDATE: si expirar_confirmaciones_vencidas ya leyó esta oferta
        # como "vencida" en su SELECT batch, esta transacción espera a que
        # ese job termine (o viceversa) en vez de que ambas pisen el estado
        # de la otra -- confirmar a tiempo no debe terminar revertido por un
        # job que arrancó con datos stale.
        oferta = get_offer_by_id_for_update(db, oferta_id)
        if oferta is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Oferta no encontrada"
            )
        if oferta.proveedor_id != proveedor_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para confirmar este pedido",
            )
        if oferta.estado != EstadoOfertaEnum.RESERVADA:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Este pedido ya no está esperando tu confirmación",
            )

        self._marcar_confirmada(db, oferta)
        db.commit()
        db.refresh(oferta)

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=oferta.solicitud.cliente_id if oferta.solicitud else None,
            proveedor_id=oferta.proveedor_id,
            evento="pedido_confirmado",
            solicitud_id=oferta.solicitud_id,
            oferta_id=oferta.id,
            estado_oferta=oferta.estado.value,
        ))
        if oferta.solicitud is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="order_confirmation_to_client_notify",
                args=(oferta.id, oferta.solicitud_id, oferta.solicitud.cliente_id, True),
                needs_background_tasks=False,
            ))
        return oferta

    def rechazar_pedido(
        self, db: Session, oferta_id: int, proveedor_id: int
    ) -> Oferta:
        """El proveedor no puede atender el pedido: su oferta se retira y el
        cliente recupera las que estaban congeladas."""
        from tdservice.app.repository.offer_repository import (
            get_offer_by_id_for_update,
        )

        # Mismo motivo que en confirmar_pedido: lock contra
        # expirar_confirmaciones_vencidas.
        oferta = get_offer_by_id_for_update(db, oferta_id)
        if oferta is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Oferta no encontrada"
            )
        if oferta.proveedor_id != proveedor_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para rechazar este pedido",
            )
        if oferta.estado != EstadoOfertaEnum.RESERVADA:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Este pedido ya no está esperando tu confirmación",
            )

        cliente_id = oferta.solicitud.cliente_id if oferta.solicitud else None
        solicitud_id = oferta.solicitud_id

        oferta.estado = EstadoOfertaEnum.CANCELADA
        oferta.fecha_vencimiento_confirmacion = None
        self.liberar_reserva(db, oferta.id)
        db.commit()
        db.refresh(oferta)

        event_bus.publish(PedidoActualizadoEvent(
            db=db,
            cliente_id=cliente_id,
            proveedor_id=oferta.proveedor_id,
            evento="pedido_rechazado",
            solicitud_id=solicitud_id,
            oferta_id=oferta.id,
            estado_oferta=oferta.estado.value,
        ))
        if cliente_id is not None:
            event_bus.publish(NotificationDispatchEvent(
                method="order_confirmation_to_client_notify",
                args=(oferta.id, solicitud_id, cliente_id, False),
                needs_background_tasks=False,
            ))
        return oferta

    def expirar_confirmaciones_vencidas(self, db: Session) -> int:
        """Libera las reservas que el proveedor no confirmó a tiempo.

        Devuelve cuántas se liberaron.
        """
        from tdservice.app.repository.offer_repository import (
            get_offer_by_id_for_update,
        )

        ahora = datetime.now()

        vencidas_ids = [
            row[0]
            for row in db.query(Oferta.id)
            .filter(
                Oferta.estado == EstadoOfertaEnum.RESERVADA,
                Oferta.fecha_vencimiento_confirmacion.isnot(None),
                Oferta.fecha_vencimiento_confirmacion <= ahora,
            )
            .all()
        ]

        liberadas = []
        for oferta_id in vencidas_ids:
            try:
                # FOR UPDATE + re-chequeo: entre el SELECT de arriba y este
                # punto el proveedor pudo confirmar/rechazar el pedido
                # (confirmar_pedido/rechazar_pedido, que ahora también
                # bloquean esta fila). Sin re-leer el estado actual acá, este
                # job revertía silenciosamente una confirmación legítima y
                # penalizaba al proveedor por algo que sí hizo a tiempo.
                oferta = get_offer_by_id_for_update(db, oferta_id)
                if (
                    oferta is None
                    or oferta.estado != EstadoOfertaEnum.RESERVADA
                    or oferta.fecha_vencimiento_confirmacion is None
                    or oferta.fecha_vencimiento_confirmacion > datetime.now()
                ):
                    db.rollback()
                    continue

                datos = (
                    oferta.id,
                    oferta.solicitud_id,
                    oferta.solicitud.cliente_id if oferta.solicitud else None,
                )
                # La oferta vuelve a ACTIVO, no a CANCELADA: el proveedor no
                # dijo que no, solo no llegó a tiempo, y su oferta puede
                # volver a competir.
                oferta.estado = EstadoOfertaEnum.ACTIVO
                oferta.fecha_aceptacion = None
                oferta.fecha_vencimiento_confirmacion = None
                # Queda contado: al liberar la reserva se borra toda huella de
                # que este proveedor no respondió a tiempo.
                if oferta.proveedor is not None:
                    oferta.proveedor.pedidos_no_confirmados = (
                        oferta.proveedor.pedidos_no_confirmados or 0
                    ) + 1
                oferta.tipo_entrega_seleccionado = None
                oferta.recargo_entrega_seleccionado = None
                oferta.tiempo_entrega_seleccionado_minutos = None
                oferta.total_final = None
                self.liberar_reserva(db, oferta.id)
                db.commit()
                liberadas.append(datos)
            except Exception:
                db.rollback()
                logger.warning(
                    "expirar_confirmaciones_vencidas: no se pudo liberar la oferta %s",
                    oferta_id,
                    exc_info=True,
                )

        for oferta_id, solicitud_id, cliente_id in liberadas:
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=cliente_id,
                proveedor_id=None,
                evento="confirmacion_expirada",
                solicitud_id=solicitud_id,
                oferta_id=oferta_id,
                estado_oferta=EstadoOfertaEnum.ACTIVO.value,
            ))
            if cliente_id is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="order_confirmation_to_client_notify",
                    args=(oferta_id, solicitud_id, cliente_id, False),
                    needs_background_tasks=False,
                ))

        return len(liberadas)

    def reiniciar_ventana_pago(self, db: Session, oferta_id: int) -> None:
        """Devuelve el plazo completo al cliente.

        Se usa cuando el proveedor anula el comprobante: el cliente tiene que
        volver a pagar, y sería injusto medirlo contra el reloj original —
        ese ya se consumió esperando la validación.
        No hace commit — el caller controla la transacción.
        """
        from tdservice.app.repository.offer_repository import get_offer_by_id

        oferta = get_offer_by_id(db, oferta_id)
        if oferta is not None:
            oferta.fecha_vencimiento_reserva = self._calcular_vencimiento_reserva(db)
            oferta.recordatorio_pago_enviado = False

    def consolidar_reserva(self, db: Session, oferta_id: int) -> None:
        """Punto de no retorno: las competidoras congeladas pasan a INACTIVO.

        Se llama cuando el pedido queda comprometido (pago verificado). A
        partir de aquí la adjudicación deja de ser reversible.
        No hace commit — el caller controla la transacción.
        """
        from tdservice.app.repository.offer_repository import get_offer_by_id

        oferta = get_offer_by_id(db, oferta_id)
        if oferta is None:
            return

        db.query(Oferta).filter(
            Oferta.solicitud_id == oferta.solicitud_id,
            Oferta.id != oferta_id,
            Oferta.estado == EstadoOfertaEnum.EN_ESPERA,
        ).update({"estado": EstadoOfertaEnum.INACTIVO})

        # El reloj de pago ya no aplica: el pedido está comprometido.
        oferta.fecha_vencimiento_reserva = None
        oferta.recordatorio_pago_enviado = False

    def liberar_reserva(self, db: Session, oferta_id: int) -> None:
        """Deshace la adjudicación: descongela a las competidoras y devuelve
        la solicitud a ACTIVO para que siga recibiendo ofertas.

        No toca el estado de la oferta reservada — de eso se encarga quien
        libera (la cancelación del proveedor o el vencimiento de la ventana
        de pago).
        No hace commit — el caller controla la transacción.
        """
        from tdservice.app.repository.offer_repository import get_offer_by_id

        oferta = get_offer_by_id(db, oferta_id)
        if oferta is None:
            return

        db.query(Oferta).filter(
            Oferta.solicitud_id == oferta.solicitud_id,
            Oferta.id != oferta_id,
            Oferta.estado == EstadoOfertaEnum.EN_ESPERA,
        ).update({"estado": EstadoOfertaEnum.ACTIVO})

        oferta.fecha_vencimiento_reserva = None
        oferta.recordatorio_pago_enviado = False

        solicitud = oferta.solicitud
        if solicitud is not None and solicitud.estado == EstadoSolicitudEnum.ACEPTADA:
            solicitud.estado = EstadoSolicitudEnum.ACTIVO
            solicitud.fecha_cierre = None

    _AVISO_PREVIO_DEFECTO_MINUTOS = 15

    def avisar_reservas_por_vencer(self, db: Session) -> int:
        """Avisa al cliente cuando a su ventana de pago le queda poco.

        Sin esto, el único mensaje que recibía era el de que ya había perdido
        la reserva, sin oportunidad de evitarlo.

        Sin evento de tiempo real a propósito: no cambia ningún estado ni
        lista — la cuenta regresiva de la pantalla ya corre sola — así que
        empujarlo por el socket sería ruido.

        Devuelve cuántos avisos se enviaron.
        """
        from tdservice.app.models.enums import EstadoTransaccionEnum
        from tdservice.app.models.Transaccion import Transaccion

        minutos_aviso = int(
            get_valor(
                db, "reserva_aviso_previo_minutos", self._AVISO_PREVIO_DEFECTO_MINUTOS
            )
        )
        # La API ya impide guardar un aviso que no quepa en la ventana, pero un
        # UPDATE directo a la tabla sí puede: sin este tope, el aviso saldría en
        # el mismo instante de aceptar la oferta.
        minutos_ventana = int(
            get_valor(
                db, "reserva_ventana_pago_minutos", self._VENTANA_PAGO_DEFECTO_MINUTOS
            )
        )
        if minutos_aviso >= minutos_ventana:
            logger.warning(
                "reserva_aviso_previo_minutos (%s) no cabe en la ventana de pago (%s): "
                "se recorta para no avisar al instante de reservar",
                minutos_aviso,
                minutos_ventana,
            )
            minutos_aviso = max(1, minutos_ventana - 1)

        ahora = datetime.now()
        limite = ahora + timedelta(minutes=minutos_aviso)

        por_vencer = (
            db.query(Oferta)
            .outerjoin(
                Transaccion,
                (Transaccion.orden_id == Oferta.id)
                & (Transaccion.estado != EstadoTransaccionEnum.CANCELADO),
            )
            .filter(
                Oferta.estado == EstadoOfertaEnum.ACEPTADA,
                Oferta.recordatorio_pago_enviado.is_(False),
                Oferta.fecha_vencimiento_reserva.isnot(None),
                Oferta.fecha_vencimiento_reserva > ahora,
                Oferta.fecha_vencimiento_reserva <= limite,
                Transaccion.id.is_(None),
            )
            .all()
        )

        avisadas = []
        for oferta in por_vencer:
            restantes = max(
                1, int((oferta.fecha_vencimiento_reserva - ahora).total_seconds() // 60)
            )
            datos = (
                oferta.id,
                oferta.solicitud_id,
                oferta.solicitud.cliente_id if oferta.solicitud else None,
                restantes,
            )
            try:
                # La bandera se marca antes de notificar: si el envío falla,
                # es preferible perder un aviso a machacar al cliente con uno
                # nuevo cada minuto hasta que venza.
                oferta.recordatorio_pago_enviado = True
                db.commit()
                avisadas.append(datos)
            except Exception:
                db.rollback()
                logger.warning(
                    "avisar_reservas_por_vencer: no se pudo marcar la oferta %s",
                    oferta.id,
                    exc_info=True,
                )

        for oferta_id, solicitud_id, cliente_id, restantes in avisadas:
            if cliente_id is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="reservation_expiring_notify",
                    args=(oferta_id, solicitud_id, cliente_id, restantes),
                    needs_background_tasks=False,
                ))

        return len(avisadas)

    def expirar_reservas_vencidas(self, db: Session) -> int:
        """Libera las reservas cuya ventana de pago venció sin pago.

        Solo aplica a reservas sin transacción viva: si el cliente ya subió
        comprobante, el reloj deja de correr aunque el proveedor todavía no
        lo haya validado — la pelota es del proveedor, no del cliente.

        Devuelve cuántas reservas se liberaron.
        """
        from tdservice.app.models.enums import EstadoTransaccionEnum
        from tdservice.app.models.Transaccion import Transaccion
        from tdservice.app.repository.offer_repository import (
            get_offer_by_id_for_update,
        )

        ahora = datetime.now()

        vencidas_ids = [
            row[0]
            for row in db.query(Oferta.id)
            .outerjoin(
                Transaccion,
                (Transaccion.orden_id == Oferta.id)
                & (Transaccion.estado != EstadoTransaccionEnum.CANCELADO),
            )
            .filter(
                Oferta.estado == EstadoOfertaEnum.ACEPTADA,
                Oferta.fecha_vencimiento_reserva.isnot(None),
                Oferta.fecha_vencimiento_reserva <= ahora,
                Transaccion.id.is_(None),
            )
            .all()
        ]

        liberadas = []
        for oferta_id in vencidas_ids:
            try:
                # FOR UPDATE + re-chequeo: entre el SELECT de arriba y este
                # punto el cliente pudo pagar (TransaccionService.create, que
                # ahora también valida fecha_vencimiento_reserva antes de
                # aceptar el pago) o el proveedor pudo intervenir. Sin
                # re-leer acá, este job liberaba una reserva que ya tenía un
                # pago validándose, dejando una Transaccion sin Entrega
                # asociada (create_for_transaccion corta si
                # tipo_entrega_seleccionado quedó en None).
                oferta = get_offer_by_id_for_update(db, oferta_id)
                if (
                    oferta is None
                    or oferta.estado != EstadoOfertaEnum.ACEPTADA
                    or oferta.fecha_vencimiento_reserva is None
                    or oferta.fecha_vencimiento_reserva > datetime.now()
                ):
                    db.rollback()
                    continue

                transaccion_viva = (
                    db.query(Transaccion.id)
                    .filter(
                        Transaccion.orden_id == oferta.id,
                        Transaccion.estado != EstadoTransaccionEnum.CANCELADO,
                    )
                    .first()
                )
                if transaccion_viva is not None:
                    db.rollback()
                    continue

                datos = (
                    oferta.id,
                    oferta.solicitud_id,
                    oferta.solicitud.cliente_id if oferta.solicitud else None,
                    oferta.proveedor_id,
                )
                oferta.estado = EstadoOfertaEnum.ACTIVO
                oferta.fecha_aceptacion = None
                oferta.tipo_entrega_seleccionado = None
                oferta.recargo_entrega_seleccionado = None
                oferta.tiempo_entrega_seleccionado_minutos = None
                oferta.total_final = None
                self.liberar_reserva(db, oferta.id)
                db.commit()
                liberadas.append(datos)
            except Exception:
                db.rollback()
                logger.warning(
                    "expirar_reservas_vencidas: no se pudo liberar la oferta %s",
                    oferta_id,
                    exc_info=True,
                )

        # Los avisos van fuera de la transacción: una notificación caída no
        # puede dejar la reserva a medio liberar.
        for oferta_id, solicitud_id, cliente_id, proveedor_id in liberadas:
            event_bus.publish(PedidoActualizadoEvent(
                db=db,
                cliente_id=cliente_id,
                proveedor_id=proveedor_id,
                evento="reserva_expirada",
                solicitud_id=solicitud_id,
                oferta_id=oferta_id,
                estado_oferta=EstadoOfertaEnum.ACTIVO.value,
            ))
            if cliente_id is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="reservation_expired_notify",
                    args=(oferta_id, solicitud_id, cliente_id, proveedor_id),
                    needs_background_tasks=False,
                ))

        return len(liberadas)

    # Una vez acá, la oferta no se mueve más: son los dos desenlaces
    # definitivos del dinero (custodia liberada/reembolsada, reserva
    # cerrada). Sin este candado, un job de expiración con datos stale (leyó
    # la oferta antes de que otra transacción la completara/cancelara) podía
    # pisar ese desenlace con un UPDATE ciego -- ver _avanzar_estado_pedido.
    _ESTADOS_OFERTA_TERMINALES: ClassVar[set[EstadoOfertaEnum]] = {
        EstadoOfertaEnum.COMPLETADA,
        EstadoOfertaEnum.CANCELADA,
    }

    def _avanzar_estado_pedido(
        self,
        db: Session, orden_id: int, nuevo_estado: EstadoOfertaEnum
    ) -> None:
        """
        Actualiza en memoria el estado de la oferta y, cuando aplica, el de
        su solicitud asociada.
        No hace commit — debe llamarse dentro de un bloque que tenga su
        propio db.commit() explícito.

        Bloquea la fila (FOR UPDATE) para serializar contra cualquier otra
        transacción concurrente sobre la misma oferta -- sin esto, dos
        llamadas casi simultáneas (ej. un job de expiración leyendo la
        oferta en un SELECT previo mientras otra transacción la completa)
        podían pisarse entre sí con un último-en-escribir-gana silencioso.
        """
        from tdservice.app.repository.offer_repository import (
            get_offer_by_id_for_update,
        )

        oferta = get_offer_by_id_for_update(db, orden_id)
        if oferta is None:
            return
        if oferta.estado in self._ESTADOS_OFERTA_TERMINALES:
            return
        oferta.estado = nuevo_estado
        estado_solicitud = self._OFERTA_A_SOLICITUD_ESTADO.get(nuevo_estado)
        if estado_solicitud and oferta.solicitud:
            oferta.solicitud.estado = estado_solicitud

    def get_ofertas_pendientes_pago(
        self,
        db: Session, cliente_id: int, page: int, limit: int
    ) -> PaginatedOfertasPendientesPagoResponse:
        """
        Retorna las ofertas aceptadas pendientes de pago del cliente
        en una sola consulta optimizada (sin N+1).
        """
        items, total = get_ofertas_aceptadas_pendientes_pago(db, cliente_id, page, limit)
        return PaginatedOfertasPendientesPagoResponse(
            items=[
                OfertaPendientePagoItem(
                    solicitud_id=row.solicitud_id,
                    solicitud_titulo=row.solicitud_titulo,
                    oferta_id=row.oferta_id,
                    proveedor_id=row.proveedor_id,
                    nombre_proveedor=row.nombre_proveedor,
                    monto_total=row.monto_total,
                    tipo_entrega_seleccionado=row.tipo_entrega_seleccionado,
                    fecha_aceptacion=row.fecha_aceptacion,
                    fecha_vencimiento_reserva=row.fecha_vencimiento_reserva,
                    created_at=row.created_at,
                )
                for row in items
            ],
            page=page,
            limit=limit,
            total=total,
            total_pages=ceil(total / limit) if total > 0 else 0,
        )


def get_request_service() -> IRequestService:
    return RequestService()
