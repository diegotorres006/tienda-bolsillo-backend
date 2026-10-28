from datetime import date
from uuid import UUID

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Body,
    Depends,
    HTTPException,
    Query,
    Request,
    Response,
    status,
)
from sqlalchemy.orm import Session

from tdservice.app.api.v1.request_controller import RequestController
from tdservice.app.core.database import get_db
from tdservice.app.core.security import (
    get_client,
    get_current_user,
    get_provider,
    require_cliente_nivel1_aprobado,
)
from tdservice.app.models import (
    EstadoSolicitudEnum,
    RolUsuarioEnum,
    TipoSolicitudEnum,
    Usuario,
)
from tdservice.app.schemas.request.nota_interna import NotaInternaCreateRequest
from tdservice.app.schemas.request.oferta import OfertaAcceptRequest
from tdservice.app.schemas.request.solicitud import (
    SolicitudCreateRequest,
    SolicitudUpdateRequest,
)
from tdservice.app.schemas.request.traspaso import TraspasoCreateRequest
from tdservice.app.schemas.response.nota_interna import NotaInternaSchema
from tdservice.app.schemas.response.oferta import (
    ModalidadEntregaEnum,
    OfertaOrdenadaSchema,
    OfertasOrdenadasPaginadasResponse,
    OrdenOfertasEnum,
)
from tdservice.app.schemas.response.solicitud import (
    PaginatedOfertasPendientesPagoResponse,
    PaginatedRequestsResponse,
    SolicitudCreateResponse,
    SolicitudDescartadaSchema,
    SolicitudReclamoSchema,
)
from tdservice.app.schemas.response.traspaso import TraspasoSchema
from tdservice.app.services.interfaces.nota_interna_service import INotaInternaService
from tdservice.app.services.interfaces.offer_service import IOfferService
from tdservice.app.services.interfaces.request_image_service import IRequestImageService
from tdservice.app.services.interfaces.request_service import IRequestService
from tdservice.app.services.interfaces.traspaso_service import ITraspasoService
from tdservice.app.services.nota_interna_service import get_nota_interna_service
from tdservice.app.services.offer_service import get_offer_service
from tdservice.app.services.request_image_service import get_request_image_service
from tdservice.app.services.request_service import get_request_service
from tdservice.app.services.traspaso_service import get_traspaso_service
from tdservice.app.utils.imagen_response import respuesta_imagen

router = APIRouter(prefix="/requests", tags=["requests"])


@router.post(
    "",
    response_model=SolicitudCreateResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Crear una nueva solicitud de artículos",
    description="""
    Crear una nueva solicitud de compra con lista de artículos.

    El cliente sube una foto (en base64) con la lista de artículos que desea comprar,
    indicando su ubicación y el radio de búsqueda para encontrar proveedores.

    **Autenticación:**
    - Requiere token JWT válido
    - Usuario debe tener rol CLIENTE_FINAL

    **Datos Requeridos:**
    - titulo: Título breve de la solicitud (3-150 caracteres)
    - descripcion: Descripción de los artículos (10-1000 caracteres)
    - fotos_base64: Fotos del pedido en base64, en orden; la primera es la portada
    - latitud: Coordenada Y del cliente (-90 a 90)
    - longitud: Coordenada X del cliente (-180 a 180)
    - radio_busqueda_km: Radio de búsqueda en km (0.5 a 500, default: 5)
    - tipo_solicitud: Tipo de solicitud indicado por el cliente
        (PRODUCTO, SERVICIO, PRODUCTO_Y_SERVICIO u OTRO)
    - categoria_ids: IDs de categorias seleccionadas por el cliente
    - categoria_otro: Texto libre cuando se selecciona la categoria "Otro"
    - cliente_direccion_id (opcional): FK a clientes_direcciones
        - Puede ser null para solicitudes sin dirección
        - Para direcciones nuevas, primero crear la dirección en POST /api/client-addresses
          y luego enviar su id aquí
    - fecha_expiracion: Fecha de vencimiento (ISO format, opcional). Si no se envía,
      se asigna automáticamente 3 días desde la creación.

        **Reglas de validacion de tipo_solicitud:**
        - El valor enviado por el cliente debe ser consistente con categorias y categoria_otro.
        - Si hay categoria "Otro", categoria_otro es obligatorio y el tipo debe ser OTRO.

    **Respuesta:**
    - Retorna los detalles de la solicitud creada con ID y timestamp

    **Errores:**
    - 400: Datos inválidos
    - 401: No autenticado
    - 403: Usuario no es cliente final
    """,
    responses={
        201: {"description": "Solicitud creada exitosamente"},
        400: {"description": "Datos inválidos o formato incorrecto"},
        401: {"description": "No autenticado"},
        403: {"description": "Usuario no tiene rol CLIENTE_FINAL"},
    },
)
def create_request(
    background_tasks: BackgroundTasks,
    request_data: SolicitudCreateRequest = Body(
        ...,
        openapi_examples={
            "sin_direccion": {
                "summary": "Solicitud sin direccion de entrega",
                "value": {
                    "titulo": "Compra rapida sin detalle de direccion",
                    "descripcion": "Necesito productos para entrega coordinada por llamada.",
                    "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                    "latitud": -0.2198,
                    "longitud": -78.5099,
                    "radio_busqueda_km": 8.5,
                    "tipo_solicitud": "PRODUCTO",
                    "categoria_ids": [1],
                    "categoria_otro": None,
                    "fecha_expiracion": "2026-03-20"
                },
            },
            "direccion_registrada": {
                "summary": "Solicitud usando direccion registrada",
                "value": {
                    "titulo": "Solicitud con direccion guardada",
                    "descripcion": "Usar mi direccion registrada para la entrega.",
                    "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                    "latitud": -0.2201,
                    "longitud": -78.5120,
                    "radio_busqueda_km": 6.0,
                    "tipo_solicitud": "SERVICIO",
                    "categoria_ids": [11],
                    "categoria_otro": None,
                    "fecha_expiracion": "2026-03-21",
                    "cliente_direccion_id": 15
                },
            },
            "solo_producto": {
                "summary": "Solicitud solo de producto",
                "value": {
                    "titulo": "Compra de materiales de ferreteria",
                    "descripcion": "Necesito cemento, pintura y herramientas para una obra pequena.",
                    "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                    "latitud": -0.2198,
                    "longitud": -78.5099,
                    "radio_busqueda_km": 8.5,
                    "tipo_solicitud": "PRODUCTO",
                    "categoria_ids": [1],
                    "categoria_otro": None,
                    "fecha_expiracion": "2026-03-20",
                    "cliente_direccion_id": None
                },
            },
            "solo_servicio": {
                "summary": "Solicitud solo de servicio",
                "value": {
                    "titulo": "Necesito asistencia legal",
                    "descripcion": "Requiero asesoria legal para contrato de arrendamiento comercial.",
                    "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                    "latitud": -0.2201,
                    "longitud": -78.5120,
                    "radio_busqueda_km": 6.0,
                    "tipo_solicitud": "SERVICIO",
                    "categoria_ids": [11],
                    "categoria_otro": None,
                    "fecha_expiracion": "2026-03-21",
                    "cliente_direccion_id": 15
                },
            },
            "producto_y_servicio": {
                "summary": "Solicitud mixta de producto y servicio",
                "value": {
                    "titulo": "Compra e instalacion para mi negocio",
                    "descripcion": "Necesito equipos de tecnologia y un servicio tecnico de instalacion.",
                    "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                    "latitud": -0.2250,
                    "longitud": -78.5000,
                    "radio_busqueda_km": 12.0,
                    "tipo_solicitud": "PRODUCTO_Y_SERVICIO",
                    "categoria_ids": [2, 11],
                    "categoria_otro": None,
                    "fecha_expiracion": "2026-03-22",
                    "cliente_direccion_id": 15
                },
            },
            "categoria_otro": {
                "summary": "Solicitud con categoria Otro",
                "value": {
                    "titulo": "Necesidad especifica personalizada",
                    "descripcion": "Busco una solucion especializada que no aparece en las categorias base.",
                    "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                    "latitud": -0.2300,
                    "longitud": -78.4950,
                    "radio_busqueda_km": 7.0,
                    "tipo_solicitud": "OTRO",
                    "categoria_ids": [10],
                    "categoria_otro": "Servicio tecnico especializado",
                    "fecha_expiracion": "2026-03-23",
                    "cliente_direccion_id": 15
                },
            },
        },
    ),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> SolicitudCreateResponse:
    """
    Create a new request for buying items with image list.

    Authenticated customer uploads a photo (base64) with the list of items
    they want to buy and their location coordinates.
    """
    cliente = get_client(db, current_user)

    return RequestController.create_request(db, cliente, request_data, background_tasks)


@router.get(
    "",
    response_model=PaginatedRequestsResponse,
    status_code=status.HTTP_200_OK,
    summary="Listar solicitudes disponibles para proveedores",
    description="""
    Obtiene todas las solicitudes disponibles para que los proveedores puedan ofertar.

    **Acceso:** Solo usuarios con rol PROVEEDOR.

    **Filtros disponibles:**
    - exclude_mine: Excluir solicitudes donde ya tengo una oferta activa (default: false)
    - estado: Filtrar por estado (ACTIVO, PENDIENTE, ACEPTADA, etc.). Default: ACTIVO
    - tipo_solicitud: Filtrar por tipo (PRODUCTO, SERVICIO, PRODUCTO_Y_SERVICIO u OTRO)
    - fecha_desde: Solicitudes creadas desde esta fecha (formato: YYYY-MM-DD)
    - fecha_hasta: Solicitudes creadas hasta esta fecha (formato: YYYY-MM-DD)
    - solo_vigentes: Excluir solicitudes expiradas (default: true)
    - orden: Ordenamiento de resultados (default: recientes)
        - recientes: Más recientes primero
        - antiguos: Más antiguas primero
        - por_vencer: Próximas a expirar primero

    **Paginación:**
    - page: Número de página (default: 1)
    - limit: Elementos por página (default: 10, máximo: 100)

    **Respuesta:**
    Para cada solicitud se incluye:
    - id, titulo, descripcion, tipo_solicitud
    - imagen_id: ID de la imagen asociada
    - estado: Estado actual
    - cantidad_ofertas: Número de ofertas activas
    - created_at, updated_at: Timestamps
    """,
    responses={
        200: {"description": "Lista de solicitudes obtenida exitosamente"},
        401: {"description": "No autenticado"},
        403: {"description": "Acceso denegado: se requiere rol PROVEEDOR"},
        404: {"description": "Proveedor no encontrado para este usuario"},
    },
)
def get_requests(
    page: int = Query(1, ge=1),
    limit: int = 10,
    exclude_mine: bool = False,
    estado: EstadoSolicitudEnum | None = None,
    tipo_solicitud: TipoSolicitudEnum | None = None,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
    solo_vigentes: bool = True,
    orden: str = "recientes",
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> PaginatedRequestsResponse:
    """
    Listar solicitudes disponibles para proveedores con filtros avanzados.

    Solo accesible para usuarios con rol PROVEEDOR. Permite filtrar por estado,
    tipo, fechas, y excluir solicitudes donde el proveedor ya tiene una oferta.
    """
    proveedor = get_provider(db, current_user)

    limit = min(limit, 100)

    return request_service.get_requests_for_provider(
        db=db,
        proveedor_id=proveedor.id,
        page=page,
        limit=limit,
        exclude_mine=exclude_mine,
        estado=estado,
        tipo_solicitud=tipo_solicitud,
        fecha_desde=fecha_desde,
        fecha_hasta=fecha_hasta,
        solo_vigentes=solo_vigentes,
        orden=orden,
    )


@router.post(
    "/{solicitud_id}/descartar",
    response_model=SolicitudDescartadaSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Descartar una solicitud sin ofertarla",
    description="""
    El proveedor autenticado descarta la solicitud indicada, sin enviarle
    una oferta. La solicitud deja de aparecer en su listado de disponibles
    (`GET /requests`), pero no se ve afectada para otros proveedores ni
    cambia su estado real.

    **Requiere autenticación JWT y rol PROVEEDOR.**

    Es idempotente: si el proveedor ya la había descartado antes, devuelve
    el registro existente en vez de duplicarlo o fallar.
    """,
    responses={
        201: {"description": "Solicitud descartada exitosamente"},
        401: {"description": "No autenticado"},
        403: {"description": "Acceso denegado: se requiere rol PROVEEDOR"},
        404: {"description": "Solicitud o proveedor no encontrado"},
    },
)
def descartar_request(
    solicitud_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
) -> SolicitudDescartadaSchema:
    """Descarta una solicitud para el proveedor autenticado."""
    proveedor = get_provider(db, current_user)
    return request_service.descartar_solicitud(
        db=db, proveedor_id=proveedor.id, solicitud_id=solicitud_id
    )


@router.post(
    "/{solicitud_id}/claim",
    response_model=SolicitudReclamoSchema,
    status_code=status.HTTP_200_OK,
    summary="Reclamar una solicitud para el local (bandeja compartida por red)",
    description="""
    Cuando varios locales de la misma red están en rango de una misma
    solicitud, el primero que abre el formulario de oferta la reclama por
    15 minutos, evitando que otro local de su propia red la oferte a la
    vez. Se llama al abrir el formulario de oferta, no solo al enviarla.

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
    responses={
        200: {"description": "Solicitud reclamada"},
        401: {"description": "No autenticado"},
        403: {"description": "Acceso denegado: se requiere rol PROVEEDOR"},
        404: {"description": "Solicitud no encontrada"},
        409: {"description": "Otro local de la red ya está respondiendo este pedido"},
    },
)
def claim_request(
    solicitud_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
) -> SolicitudReclamoSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado: se requiere rol PROVEEDOR",
        )

    local_id = current_user.local_id_operado
    if local_id is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene un local configurado",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene perfil de proveedor configurado",
        )

    return request_service.reclamar_solicitud(
        db=db, solicitud_id=solicitud_id, local_id=local_id, proveedor_id=proveedor.id
    )


@router.get(
    "/{solicitud_id}/notes",
    response_model=list[NotaInternaSchema],
    status_code=status.HTTP_200_OK,
    summary="Notas internas de una solicitud (Fase 3 / HU-2b)",
    description="""
    Hilo de coordinación interna de la red de proveedor sobre esta
    solicitud (dueño + sucursales), invisible para el cliente. La
    visibilidad es por pertenencia a la red, no por si esa sucursal recibió
    la solicitud en su bandeja por matching de radio.

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
)
def get_request_notes(
    solicitud_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    nota_interna_service: INotaInternaService = Depends(get_nota_interna_service),
) -> list[NotaInternaSchema]:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado: se requiere rol PROVEEDOR",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene un proveedor configurado",
        )

    return nota_interna_service.listar_notas(db, solicitud_id, proveedor.id)


@router.post(
    "/{solicitud_id}/notes",
    response_model=NotaInternaSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Agregar una nota interna a una solicitud (Fase 3 / HU-2b)",
    description="""
    Escribe en el hilo de coordinación interna de la red sobre esta
    solicitud. El resto de la red (dueño + sucursales activas) recibe una
    notificación push.

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
)
def create_request_note(
    solicitud_id: int,
    nota_data: NotaInternaCreateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    nota_interna_service: INotaInternaService = Depends(get_nota_interna_service),
) -> NotaInternaSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado: se requiere rol PROVEEDOR",
        )

    return nota_interna_service.crear_nota(
        db, background_tasks, solicitud_id, current_user, nota_data.mensaje
    )


@router.post(
    "/{solicitud_id}/transfer",
    response_model=TraspasoSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Trasladar una solicitud a otro local de tu red (Fase 4 / HU-2c)",
    description="""
    Propone el traslado a otro local de la misma red. No es "avisar y ya":
    el destino tiene 10 minutos para confirmar (`POST /transfers/{id}/ack`)
    antes de que el sistema lo escale solo al siguiente local de la cadena.

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
)
def transfer_request(
    solicitud_id: int,
    transfer_data: TraspasoCreateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    traspaso_service: ITraspasoService = Depends(get_traspaso_service),
) -> TraspasoSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado: se requiere rol PROVEEDOR",
        )

    return traspaso_service.crear_traspaso(
        db,
        solicitud_id,
        current_user,
        transfer_data.destino_local_id,
        oferta_id=transfer_data.oferta_id,
    )


@router.get(
    "/my-requests",
    response_model=PaginatedRequestsResponse,
    status_code=status.HTTP_200_OK,
    summary="Listar mis solicitudes (solo clientes)",
    description="""
    Obtiene las solicitudes creadas por el cliente autenticado.

    **Acceso:** Solo usuarios con rol CLIENTE_FINAL.

    El endpoint soporta paginación mediante query parameters:
    - page: Número de página (default: 1)
    - limit: Cantidad de elementos por página (default: 10, máximo: 100)

    Para cada solicitud se incluye:
    - id: ID de la solicitud
    - titulo: Título de la solicitud
    - descripcion: Descripción de la solicitud
    - estado: Estado actual de la solicitud
    - tipo_solicitud: Tipo de solicitud (PRODUCTO, SERVICIO, PRODUCTO_Y_SERVICIO u OTRO)
    - imagen_id: Identificador de la imagen asociada (si existe)
    - cantidad_ofertas: Cantidad de ofertas activas recibidas
    - created_at: Fecha de creación
    - updated_at: Fecha de última actualización

    **Nota para proveedores:** Use GET /api/requests para ver solicitudes disponibles.
    """,
    responses={
        200: {"description": "Lista de solicitudes obtenida exitosamente"},
        401: {"description": "No autenticado"},
        403: {"description": "Acceso denegado: se requiere rol CLIENTE_FINAL"},
        404: {"description": "Cliente no encontrado para este usuario"},
    },
)
def get_my_requests(
    page: int = Query(1, ge=1),
    limit: int = 10,
    estado: list[str] | None = Query(default=None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> PaginatedRequestsResponse:
    """
    Obtener mis solicitudes (solo para clientes).

    Retorna las solicitudes creadas por el cliente autenticado con paginación.
    Los proveedores deben usar GET /api/requests para ver solicitudes disponibles.
    """
    cliente = get_client(db, current_user)
    return request_service.get_my_requests(db, cliente.id, page, limit, estados=estado or None)


@router.get(
    "/mis-ofertas-pendientes-pago",
    response_model=PaginatedOfertasPendientesPagoResponse,
    status_code=status.HTTP_200_OK,
    summary="Listar ofertas aceptadas pendientes de pago (solo clientes)",
    description="""
    Retorna en una sola consulta optimizada las ofertas ACEPTADAS de las solicitudes
    ACEPTADAS del cliente autenticado, con el nombre del proveedor incluido.

    Elimina el problema N+1 de consultar las ofertas solicitud por solicitud.

    **Paginación:**
    - page: Número de página (default: 1)
    - limit: Elementos por página (default: 20, máximo: 100)
    """,
)
def get_mis_ofertas_pendientes_pago(
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> PaginatedOfertasPendientesPagoResponse:
    cliente = get_client(db, current_user)
    return request_service.get_ofertas_pendientes_pago(db, cliente.id, page, limit)


@router.get(
    "/{request_id}",
    response_model=SolicitudCreateResponse,
    status_code=status.HTTP_200_OK,
    summary="Obtener una solicitud por ID",
    description="""
    Obtiene los detalles de una solicitud específica por su ID.

    **Control de Acceso:**
    - CLIENTE_FINAL: Solo puede ver sus propias solicitudes.
    - PROVEEDOR: Puede ver cualquier solicitud activa.
    - Requiere autenticación JWT.

    **Respuesta:**
    - Retorna los detalles completos de la solicitud incluyendo imagen_id

    **Errores:**
    - 401: No autenticado
    - 403: No tienes permiso para ver esta solicitud
    - 404: Solicitud no encontrada
    """,
    responses={
        200: {"description": "Solicitud encontrada"},
        401: {"description": "No autenticado"},
        403: {"description": "No tienes permiso para ver esta solicitud"},
        404: {"description": "Solicitud no encontrada"},
    },
)
def get_request_by_id(
    request_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> SolicitudCreateResponse:
    """Obtiene los detalles de una solicitud por su ID.

    - Clientes pueden ver solo sus propias solicitudes.
    - Proveedores pueden ver cualquier solicitud activa.
    """
    user_roles = [role.rol for role in current_user.roles if role.activo]

    if RolUsuarioEnum.PROVEEDOR in user_roles:
        return request_service.get_request_by_id_for_provider(db, request_id)
    elif RolUsuarioEnum.CLIENTE_FINAL in user_roles:
        cliente = get_client(db, current_user)
        return request_service.get_request_by_id(db, cliente.id, request_id)
    else:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Tu rol no tiene permiso para acceder a este endpoint",
        )


@router.get(
    "/{request_id}/offers",
    response_model=OfertasOrdenadasPaginadasResponse,
    status_code=status.HTTP_200_OK,
    summary="Listar ofertas de una solicitud con filtros y paginación",
    description="""
Retorna las ofertas activas de una solicitud, filtradas por modalidad de entrega
y ordenadas según el criterio indicado, con soporte de paginación.

**Criterios de orden (`orden`):**
- `mejor_precio` *(default)*: ordena por el precio total mínimo de la oferta, de menor a mayor.
- `mas_cercano`: ordena por distancia Haversine entre el cliente y el local del proveedor.
  Las ofertas sin ubicación registrada aparecen al final, ordenadas por precio.
- `recomendado`: algoritmo ponderado **70% precio + 30% distancia** con normalización min-max.
  Balanza entre el mejor precio y la mayor cercanía.

**Filtro de modalidad (`modalidad`):**
- `todas` *(default)*: no aplica filtro de modalidad; muestra todas las ofertas.
- `domicilio`: solo ofertas que incluyen envío a domicilio (`ofrece_envio_domicilio = true`).
- `retiro_local`: solo ofertas que permiten retiro en el local físico (`ofrece_retiro_tienda = true`).

Los parámetros `orden` y `modalidad` son **combinables** entre sí de forma libre.
Por ejemplo: `orden=mejor_precio&modalidad=domicilio` devuelve solo ofertas con envío,
ordenadas de menor a mayor precio.

**Paginación:**
- `page`: número de página (inicia en 1).
- `limit`: cantidad de ofertas por página (1–50, default: 10).
- La respuesta incluye `total`, `total_pages` y los parámetros aplicados (`orden`, `modalidad`).

**Control de acceso:**
- Solo el cliente propietario de la solicitud puede acceder.
- Requiere autenticación JWT con rol `CLIENTE_FINAL`.
    """,
    responses={
        401: {"description": "No autenticado"},
        403: {"description": "No eres el propietario de esta solicitud"},
        404: {"description": "Solicitud no encontrada"},
    },
)
def get_request_offers(
    request_id: int,
    orden: OrdenOfertasEnum = Query(
        OrdenOfertasEnum.MEJOR_PRECIO,
        description="Criterio de ordenamiento: `mejor_precio` | `mas_cercano` | `recomendado`",
    ),
    modalidad: ModalidadEntregaEnum = Query(
        ModalidadEntregaEnum.TODAS,
        description="Filtro de modalidad de entrega: `todas` | `domicilio` | `retiro_local`",
    ),
    page: int = Query(1, ge=1, description="Número de página (inicia en 1)"),
    limit: int = Query(10, ge=1, le=50, description="Ofertas por página (máximo 50)"),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertasOrdenadasPaginadasResponse:
    cliente = get_client(db, current_user)
    return offer_service.get_offers_for_request_filtered(
        db=db,
        solicitud_id=request_id,
        cliente_id=cliente.id,
        orden=orden,
        modalidad=modalidad,
        page=page,
        limit=limit,
    )


@router.get(
    "/{request_id}/offers/{offer_id}",
    response_model=OfertaOrdenadaSchema,
    status_code=status.HTTP_200_OK,
    summary="Obtener detalle de una oferta específica",
    description="""
    Obtiene los detalles completos de una oferta específica de una solicitud.

    **Acceso:** Solo usuarios con rol CLIENTE_FINAL.
    Solo puede acceder a ofertas de sus propias solicitudes.

    **Respuesta:**
    - Información completa de la oferta incluyendo detalles, proveedor, local
    - Distancia y score ponderado (si está disponible)
    - Estado de la oferta

    **Errores:**
    - 401: No autenticado
    - 403: No tienes permiso para ver esta oferta
    - 404: Solicitud u oferta no encontrada
    """,
    responses={
        200: {"description": "Oferta encontrada"},
        401: {"description": "No autenticado"},
        403: {"description": "No tienes permiso para ver esta oferta"},
        404: {"description": "Solicitud u oferta no encontrada"},
    },
)
def get_offer_detail(
    request_id: int,
    offer_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertaOrdenadaSchema:
    """
    Obtiene el detalle de una oferta específica de una solicitud.

    - CLIENTE: puede acceder a ofertas de sus propias solicitudes.
    - PROVEEDOR: puede acceder a sus propias ofertas.
    """
    from tdservice.app.models.Proveedor import Proveedor as ProveedorModel
    from tdservice.app.repository.offer_repository import get_offer_by_id

    proveedor = db.query(ProveedorModel).filter(
        ProveedorModel.usuario_id == current_user.id
    ).first()
    if proveedor:
        oferta = get_offer_by_id(db, offer_id)
        if (
            not oferta
            or oferta.proveedor_id != proveedor.id
            or oferta.solicitud_id != request_id
        ):
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Oferta no encontrada",
            )
        return offer_service.build_oferta_ordenada_schema(oferta)

    cliente = get_client(db, current_user)
    return request_service.get_offer_detail(
        db=db,
        cliente_id=cliente.id,
        solicitud_id=request_id,
        oferta_id=offer_id,
    )


@router.post(
    "/{request_id}/offers/{offer_id}/accept",
    response_model=OfertaOrdenadaSchema,
    status_code=status.HTTP_200_OK,
    summary="Aceptar una oferta",
    description="""
    Acepta una oferta específica de una solicitud.

    **Acceso:** Solo usuarios con rol CLIENTE_FINAL.
    Solo puede aceptar ofertas de sus propias solicitudes.

    **Operación Atómica:**
    Al aceptar una oferta, se realizan las siguientes acciones:
    1. La oferta seleccionada se marca como ACEPTADA
    2. La solicitud se marca como ACEPTADA
    3. Las demás ofertas de la solicitud se marcan como INACTIVAS

    **Validaciones:**
    - La solicitud debe existir y pertenecer al cliente
    - La oferta debe existir y pertenecer a la solicitud
    - La oferta debe estar en estado ACTIVO
    - El body debe indicar `tipo_entrega` como `RETIRO_TIENDA` o `ENVIO_DOMICILIO`

    **Errores:**
    - 400: La oferta no está activa o ya fue aceptada
    - 401: No autenticado
    - 403: No tienes permiso para aceptar esta oferta
    - 404: Solicitud u oferta no encontrada
    """,
    responses={
        200: {"description": "Oferta aceptada exitosamente"},
        400: {"description": "La oferta no está activa"},
        401: {"description": "No autenticado"},
        403: {"description": "No tienes permiso para aceptar esta oferta"},
        404: {"description": "Solicitud u oferta no encontrada"},
    },
)
def accept_offer(
    request_id: int,
    offer_id: int,
    accept_data: OfertaAcceptRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertaOrdenadaSchema:
    """
    Acepta una oferta específica de una solicitud.

    Al aceptar, se actualizan los estados de forma atómica:
    - Oferta seleccionada: ACEPTADA
    - Solicitud: ACEPTADA
    - Otras ofertas: INACTIVAS
    - Se persiste la modalidad elegida y el total final

    Solo el cliente propietario puede aceptar ofertas.
    """
    cliente = require_cliente_nivel1_aprobado(db, current_user)

    return request_service.accept_offer(
        db=db,
        cliente_id=cliente.id,
        solicitud_id=request_id,
        oferta_id=offer_id,
        accept_data=accept_data,
        background_tasks=background_tasks,
    )


@router.post(
    "/{request_id}/offers/{offer_id}/reject",
    response_model=OfertaOrdenadaSchema,
    status_code=status.HTTP_200_OK,
    summary="Rechazar una oferta",
    description="""
    Rechaza una oferta específica de una solicitud.

    **Acceso:** Solo usuarios con rol CLIENTE_FINAL.
    Solo puede rechazar ofertas de sus propias solicitudes.

    **Efectos:**
    La oferta pasa a estado RECHAZADA. La solicitud no cambia de estado y
    sigue pudiendo recibir/aceptar otras ofertas.

    **Validaciones:**
    - La solicitud debe existir y pertenecer al cliente
    - La oferta debe existir y pertenecer a la solicitud
    - La oferta debe estar en estado ACTIVO

    **Errores:**
    - 400: La oferta no está activa
    - 401: No autenticado
    - 403: No tienes permiso para rechazar esta oferta
    - 404: Solicitud u oferta no encontrada
    """,
    responses={
        200: {"description": "Oferta rechazada exitosamente"},
        400: {"description": "La oferta no está activa"},
        401: {"description": "No autenticado"},
        403: {"description": "No tienes permiso para rechazar esta oferta"},
        404: {"description": "Solicitud u oferta no encontrada"},
    },
)
def reject_offer(
    request_id: int,
    offer_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
) -> OfertaOrdenadaSchema:
    """
    Rechaza una oferta específica de una solicitud.

    Solo el cliente propietario puede rechazar ofertas.
    """
    cliente = get_client(db, current_user)

    return request_service.reject_offer(
        db=db,
        cliente_id=cliente.id,
        solicitud_id=request_id,
        oferta_id=offer_id,
    )


@router.post(
    "/{request_id}/republicar",
    response_model=SolicitudCreateResponse,
    status_code=status.HTTP_200_OK,
    summary="Republicar un pedido vencido o cancelado",
    description=(
        "Revive un pedido en un toque, con un plazo nuevo. Reusa la foto, las "
        "categorías y la dirección: lo único vencido era el plazo."
    ),
)
def republicar_request(
    request_id: int,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
):
    cliente = get_client(db, current_user)
    return request_service.republicar_solicitud(
        db=db,
        cliente_id=cliente.id,
        solicitud_id=request_id,
        background_tasks=background_tasks,
    )


@router.post(
    "/{request_id}/close",
    response_model=SolicitudCreateResponse,
    status_code=status.HTTP_200_OK,
    summary="Cancelar una solicitud manualmente",
    description="""
    Cancela manualmente una solicitud por parte del cliente que la creó,
    antes de que se haya aceptado ninguna oferta.

    **Acceso:** Solo usuarios con rol CLIENTE_FINAL.
    Solo el cliente creador de la solicitud puede cancelarla.

    **Restricciones:**
    - Solo se pueden cancelar solicitudes en estado ACTIVO.

    **Efectos:**
    - La solicitud pasa a estado CANCELADA.
    - Se registra la fecha y hora de cancelación en el campo `fecha_cierre`.
    """,
)
def close_request(
    request_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> SolicitudCreateResponse:
    """
    Cancela manualmente una solicitud del cliente autenticado.
    """
    cliente = get_client(db, current_user)
    return request_service.close_request(
        db=db,
        cliente_id=cliente.id,
        solicitud_id=request_id,
    )


@router.put(
    "/{request_id}",
    response_model=SolicitudCreateResponse,
    status_code=status.HTTP_200_OK,
    summary="Actualizar una solicitud",
)
def update_request(
    request_id: int,
    update_data: SolicitudUpdateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> SolicitudCreateResponse:
    """Actualiza una solicitud existente del cliente autenticado."""
    cliente = get_client(db, current_user)
    return RequestController.update_request(db, cliente, request_id, update_data, background_tasks)


@router.delete(
    "/{request_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar una solicitud",
)
def delete_request(
    request_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
) -> None:
    """Elimina (soft) una solicitud del cliente autenticado."""
    cliente = get_client(db, current_user)
    RequestController.delete_request(db, cliente, request_id)


@router.get(
    "/images/{imagen_id}",
    response_class=Response,
    status_code=status.HTTP_200_OK,
    summary="Obtener imagen de solicitud",
    description="""
    Obtiene una imagen de solicitud por su ID.
    
    **Control de Acceso:**
    - El cliente propietario de la solicitud puede acceder
    - Cualquier usuario con rol PROVEEDOR puede acceder
    
    **Autenticación:**
    - Requiere token JWT válido
    - Usuario debe tener rol CLIENTE_FINAL o PROVEEDOR

    **Parámetros:**
    - imagen_id: UUID de la imagen a obtener

    **Respuesta:**
    - Los bytes de la imagen, con su propio Content-Type y un ETag para que
      el cliente revalide en vez de volver a bajarla.

    **Errores:**
    - 304: El cliente ya tiene esta versión de la imagen
    - 401: No autenticado
    - 403: No tienes permiso para ver esta imagen
    - 404: Imagen no encontrada
    """,
    responses={
        200: {"description": "Imagen encontrada", "content": {"image/*": {}}},
        401: {"description": "No autenticado"},
        403: {"description": "No tienes permiso para ver esta imagen"},
        404: {"description": "Imagen no encontrada"},
    },
)
def get_request_image(
    imagen_id: UUID,
    request: Request,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
    offer_service: IOfferService = Depends(get_offer_service),
    request_image_service: IRequestImageService = Depends(get_request_image_service),
) -> Response:
    """
    Obtiene una imagen de solicitud.

    Acceso permitido para:
    - Cliente propietario de la solicitud
    - Cualquier proveedor
    """
    user_roles = [role.rol for role in current_user.roles if role.activo]

    if RolUsuarioEnum.PROVEEDOR in user_roles:
        return respuesta_imagen(
            *request_image_service.get_request_image(db, imagen_id), request
        )

    if RolUsuarioEnum.CLIENTE_FINAL in user_roles:
        cliente = get_client(db, current_user)

        solicitud = request_image_service.get_solicitud_by_imagen_id(db, imagen_id)

        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Imagen no encontrada"
            )

        if solicitud.cliente_id != cliente.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes permiso para ver esta imagen",
            )

        return respuesta_imagen(
            *request_image_service.get_request_image(db, imagen_id), request
        )

    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="Tu rol no tiene permiso para acceder a este endpoint",
    )
