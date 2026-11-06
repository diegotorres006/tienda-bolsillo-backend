from datetime import date
from uuid import UUID

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Depends,
    HTTPException,
    Query,
    Request,
    Response,
    status,
)
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import (
    get_current_user,
    require_proveedor_nivel1_aprobado,
)
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.models.Suscripcion import SuscripcionNegocio
from tdservice.app.utils.launch_bonus import resolve_subscription_local
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.enums import EstadoOfertaEnum
from tdservice.app.repository.offer_image_repository import get_offer_image_by_id
from tdservice.app.repository.offer_repository import get_offer_by_id
from tdservice.app.schemas.request.oferta import (
    OfertaCreateRequest,
    OfertaUpdateRequest,
)
from tdservice.app.schemas.response.oferta import (
    DistanciaEstimadaSchema,
    OfertaSchema,
    OfferReadinessSchema,
    PaginatedOffersResponse,
)
from tdservice.app.services.interfaces.offer_service import IOfferService
from tdservice.app.services.interfaces.request_service import IRequestService
from tdservice.app.services.offer_service import get_offer_service
from tdservice.app.services.request_service import get_request_service
from tdservice.app.utils.imagen_response import respuesta_imagen

router = APIRouter(prefix="/offers", tags=["offers"])


def _can_access_offer(db: Session, current_user: Usuario, oferta) -> bool:
    proveedor = current_user.proveedor_operado
    if proveedor is not None and oferta.proveedor_id == proveedor.id:
        return True

    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if cliente is not None and oferta.solicitud is not None:
        return oferta.solicitud.cliente_id == cliente.id

    return False


def _assert_offer_access(db: Session, current_user: Usuario, oferta) -> None:
    if not _can_access_offer(db, current_user, oferta):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="No autorizado para ver esta oferta",
        )


@router.post(
    "/",
    response_model=OfertaSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear una nueva oferta",
    description="""
    Crea una nueva oferta para una solicitud específica.

    Requiere autenticación JWT y rol PROVEEDOR.

    El endpoint:
    - Crea la imagen de la oferta si se proporciona imagen_base64
    - Crea la oferta principal con subtotal de productos y logística
    - Crea los detalles de la oferta asociados
    """,
)
def create_offer(
    offer_data: OfertaCreateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertaSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado: se requiere rol PROVEEDOR",
        )

    # proveedor_operado resuelve tanto al dueño como a una cuenta delegada
    # de sucursal (Fase 2 / HU-2a) -- para ambos casos es la MISMA red, así
    # que la suscripción y el nivel de abajo siempre se validan contra el
    # dueño de la facturación, nunca contra el miembro (Brecha 4).
    # require_proveedor_nivel1_aprobado exige negocio verificado (Nivel 1
    # aprobado) y al menos una cuenta bancaria activa -- sin esto, hoy
    # nada bloqueaba a un proveedor en PERFIL_INCOMPLETO/PENDIENTE de
    # ofertar.
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    if not proveedor.locales:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El proveedor no tiene locales configurados",
        )

    try:
        local_id = resolve_subscription_local(db, proveedor.id, offer_data.local_id, current_user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    suscripcion = db.query(SuscripcionNegocio).filter(SuscripcionNegocio.local_id == local_id).first()
    if not suscripcion or not suscripcion.permite_ofertar:
        raise HTTPException(status_code=403, detail="La suscripción de este local no está activa.")
    offer_data.proveedor_id = proveedor.id
    offer_data.local_id = local_id

    return offer_service.create_offer(db, offer_data, background_tasks)



@router.put(
    "/{offer_id}",
    response_model=OfertaSchema,
    status_code=status.HTTP_200_OK,
    summary="Actualizar una oferta existente",
    description="""
    Actualiza una oferta existente.

    Requiere autenticación JWT y rol PROVEEDOR.
    Solo el proveedor propietario de la oferta puede actualizarla.

    El endpoint permite actualizar:
    - Descripción de la oferta
    - Subtotal de productos y logística
    - Estado de la oferta
    - Imagen de la oferta (si se proporciona imagen_base64)
    - Detalles de la oferta (se reemplazan completamente)
    """,
)
def update_offer(
    offer_id: int,
    offer_data: OfertaUpdateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertaSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene perfil de proveedor configurado",
        )

    return offer_service.update_offer(db, offer_id, offer_data, proveedor.id, background_tasks)


@router.post(
    "/{offer_id}/cancel",
    response_model=OfertaSchema,
    status_code=status.HTTP_200_OK,
    summary="Cancelar una oferta",
    description="""
    Cancela una oferta propia, antes de que el cliente la haya aceptado.

    Requiere autenticación JWT y rol PROVEEDOR.
    Solo el proveedor propietario de la oferta puede cancelarla.
    Solo se permite cancelar ofertas en estado ACTIVO.
    """,
)
def cancel_offer(
    offer_id: int,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertaSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene perfil de proveedor configurado",
        )

    return offer_service.cancelar_oferta(db, offer_id, proveedor.id, background_tasks)


@router.post(
    "/{offer_id}/confirmar",
    status_code=status.HTTP_200_OK,
    summary="Confirmar un pedido reservado",
    description="""
    El proveedor confirma que puede atender el pedido que le reservaron.

    Recién después de esto el cliente puede pagar: si pagara antes y el
    proveedor rechazara, habría que devolver el dinero.
    Solo aplica a ofertas en estado RESERVADA.
    """,
)
def confirmar_pedido(
    offer_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
):
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    oferta = request_service.confirmar_pedido(db, offer_id, proveedor.id)
    return {"id": oferta.id, "estado": oferta.estado.value}


@router.post(
    "/{offer_id}/rechazar",
    status_code=status.HTTP_200_OK,
    summary="Rechazar un pedido reservado",
    description="""
    El proveedor indica que no puede atender el pedido reservado.

    Su oferta queda cancelada y las ofertas competidoras que estaban
    congeladas vuelven a estar disponibles para el cliente.
    """,
)
def rechazar_pedido(
    offer_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    request_service: IRequestService = Depends(get_request_service),
):
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    oferta = request_service.rechazar_pedido(db, offer_id, proveedor.id)
    return {"id": oferta.id, "estado": oferta.estado.value}


@router.get(
    "/my-offers",
    response_model=PaginatedOffersResponse,
    status_code=status.HTTP_200_OK,
    summary="Listar mis ofertas",
    description="""
    Obtiene todas las ofertas creadas por el proveedor autenticado.

    Requiere autenticación JWT y rol PROVEEDOR.

    El endpoint soporta paginación mediante query parameters:
    - page: Número de página (default: 1)
    - limit: Cantidad de elementos por página (default: 10, máximo: 100)
    - estado: uno o varios estados para filtrar las ofertas (repetir el
      parámetro para varios, ej. ?estado=ACEPTADA&estado=COMPLETADA).
      Valores: ACTIVO, RESERVADA, EN_ESPERA, ACEPTADA, EN_PROCESO, COMPLETADA,
      CANCELADA, INACTIVO, RECHAZADA. Si no se proporciona, retorna todas.

    Las ofertas se ordenan por fecha de creación descendente.
    """,
)
def get_my_offers(
    page: int = 1,
    limit: int = 10,
    estado: list[EstadoOfertaEnum] | None = Query(default=None),
    solicitud_id: int | None = None,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    offer_service: IOfferService = Depends(get_offer_service),
) -> PaginatedOffersResponse:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene perfil de proveedor configurado",
        )

    limit = min(limit, 100)

    # Una cuenta delegada de sucursal solo ve lo que su propio local ofertó
    # (Brecha 1); el dueño sigue viendo toda la red, sin filtrar.
    return offer_service.get_my_offers(
        db, proveedor.id, page, limit, estado, solicitud_id,
        fecha_desde, fecha_hasta, current_user.local_operado_id,
    )


@router.get(
    "/readiness",
    response_model=OfferReadinessSchema,
    status_code=status.HTTP_200_OK,
    summary="Verificar prerequisitos para ofertar",
    description="""
    Verifica si el proveedor autenticado cumple los prerequisitos para
    emitir ofertas:

    - tiene_cuenta_bancaria: al menos una cuenta bancaria activa (bloqueante)
    - local_con_coordenadas: el local tiene una dirección activa con
      latitud/longitud (no bloquea, pero sin coordenadas la oferta se
      muestra al final del listado del cliente)
    - puede_ofertar: resumen de los requisitos bloqueantes

    Pensado para consultarse al abrir la pantalla de crear oferta y
    mostrar advertencias tempranas en lugar de bloquear al final.
    """,
)
def get_offer_readiness(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfferReadinessSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene perfil de proveedor configurado",
        )

    return offer_service.get_offer_readiness(db, proveedor)


@router.get(
    "/distancia",
    response_model=DistanciaEstimadaSchema,
    status_code=status.HTTP_200_OK,
    summary="Distancia estimada al cliente, antes de crear la oferta",
    description="""
    Mismo cálculo que se guarda en la oferta ya creada
    (distancia_conduccion_km/modo_calculo_distancia), adelantado para que
    el proveedor lo vea mientras arma su oferta y decida el costo de envío
    con ese dato a la vista en vez de a ciegas.

    Ambos campos vienen en null si falta alguna coordenada (solicitud sin
    ubicación, local sin dirección activa) -- no es un error, es "no hay
    dato todavía".
    """,
)
def get_distancia_estimada(
    solicitud_id: int = Query(...),
    local_id: int = Query(...),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    offer_service: IOfferService = Depends(get_offer_service),
) -> DistanciaEstimadaSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )

    proveedor = current_user.proveedor_operado
    if proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El usuario no tiene perfil de proveedor configurado",
        )

    return offer_service.estimar_distancia_para_oferta(
        db, solicitud_id, local_id, proveedor
    )


@router.get(
    "/images/{image_id}",
    response_class=Response,
    status_code=status.HTTP_200_OK,
    summary="Obtener una imagen de oferta por ID",
    description="""
    Obtiene los bytes de una imagen de oferta, con su propio Content-Type y
    un ETag para que el cliente revalide en vez de volver a bajarla.
    """,
    responses={
        200: {"description": "Imagen encontrada", "content": {"image/*": {}}},
        304: {"description": "El cliente ya tiene esta versión de la imagen"},
    },
)
def get_offer_image(
    image_id: UUID,
    request: Request,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
) -> Response:
    image = get_offer_image_by_id(db, image_id)
    if not image:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Imagen de oferta con ID {image_id} no encontrada",
        )

    if image.oferta is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Imagen de oferta sin relación válida",
        )

    _assert_offer_access(db, current_user, image.oferta)

    return respuesta_imagen(image.contenido, image.mime_type, request)


@router.get(
    "/{offer_id}/proforma",
    response_class=Response,
    status_code=status.HTTP_200_OK,
    summary="Descargar la proforma en PDF de una oferta",
    description="""
    Descarga el PDF de la proforma adjunta a la oferta, si tiene una.

    Mismo control de acceso que las imágenes: proveedor dueño de la
    oferta o cliente dueño de la solicitud.
    """,
    responses={
        200: {"description": "PDF encontrado", "content": {"application/pdf": {}}},
        404: {"description": "La oferta no tiene proforma adjunta"},
    },
)
def get_offer_proforma(
    offer_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
) -> Response:
    oferta = get_offer_by_id(db, offer_id)
    if not oferta:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Oferta con ID {offer_id} no encontrada",
        )

    _assert_offer_access(db, current_user, oferta)

    if oferta.proforma is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Esta oferta no tiene proforma adjunta",
        )

    return Response(
        content=oferta.proforma.contenido_pdf,
        media_type=oferta.proforma.mime_type,
        headers={
            "Content-Disposition": f'inline; filename="{oferta.proforma.nombre_archivo}"'
        },
    )


@router.get(
    "/{offer_id}",
    response_model=OfertaSchema,
    status_code=status.HTTP_200_OK,
    summary="Obtener una oferta por ID",
    description="Obtiene una oferta específica por su ID. Requiere autenticación JWT.",
)
def get_offer_by_id_endpoint(
    offer_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    offer_service: IOfferService = Depends(get_offer_service),
) -> OfertaSchema:
    oferta = get_offer_by_id(db, offer_id)
    if not oferta:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Oferta con ID {offer_id} no encontrada",
        )

    _assert_offer_access(db, current_user, oferta)

    return offer_service._build_oferta_schema(oferta)
