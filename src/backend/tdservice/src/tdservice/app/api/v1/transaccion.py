from datetime import date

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
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import (
    get_client,
    get_current_user,
    get_provider,
    require_cliente_nivel1_aprobado,
    require_permission,
    require_proveedor_nivel1_aprobado,
)
from tdservice.app.models.enums import EstadoTransaccionEnum
from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.request.entrega import (
    DisputaCreateRequest,
    DisputaResolucionRequest,
    EntregaConfirmRequest,
    EntregaEstadoUpdateRequest,
    EntregaRegistroRequest,
)
from tdservice.app.schemas.request.transaccion import (
    TransaccionAnularRequest,
    TransaccionCreateRequest,
    TransaccionUpdateRequest,
)
from tdservice.app.schemas.response.transaccion import (
    PaginatedTransaccionResponse,
    TransaccionResponse,
)
from tdservice.app.services.entrega_service import get_entrega_service
from tdservice.app.services.interfaces.entrega_service import IEntregaService
from tdservice.app.services.interfaces.transaccion_service import ITransaccionService
from tdservice.app.services.transaccion_service import get_transaccion_service
from tdservice.app.utils.imagen_response import respuesta_imagen

router = APIRouter(prefix="/transacciones", tags=["Transacciones"])


def _sin_codigo_para_proveedor(transaccion) -> TransaccionResponse:
    """Un proveedor nunca debe recibir el código de confirmación de entrega
    en la respuesta: si lo viera podría marcar la entrega como completada
    sin que el cliente se lo haya mostrado."""
    response = TransaccionResponse.model_validate(transaccion)
    response.codigo_verificacion = None
    if response.entrega is not None:
        response.entrega.codigo_confirmacion = None
    return response


@router.post(
    "/",
    response_model=TransaccionResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Registrar pago manual por transferencia",
    description=(
        "El cliente final registra el pago de una oferta aceptada "
        "adjuntando la foto del comprobante de transferencia."
    ),
)
def create(
    data: TransaccionCreateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    cliente = require_cliente_nivel1_aprobado(db, current_user)
    return transaccion_service.create(db, data, current_user, cliente.id, background_tasks)


@router.put(
    "/{transaccion_id}",
    response_model=TransaccionResponse,
    summary="Actualizar transacción (solo cliente, solo en PENDIENTE)",
    description=(
        "El cliente puede modificar monto, fecha de pago y foto del comprobante "
        "mientras la transacción siga en estado PENDIENTE."
    ),
)
def update_by_client(
    transaccion_id: int,
    data: TransaccionUpdateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    cliente = get_client(db, current_user)
    return transaccion_service.update_by_client(
        db, transaccion_id, data, current_user, cliente.id, background_tasks
    )


@router.patch(
    "/{transaccion_id}/validar",
    response_model=TransaccionResponse,
    summary="Validar transferencia (solo proveedor)",
    description=(
        "El proveedor marca la transacción como VALIDADA "
        "luego de confirmar que la transferencia bancaria es válida."
    ),
)
def validar(
    transaccion_id: int,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    resultado = transaccion_service.validar(
        db, transaccion_id, current_user, proveedor.id, background_tasks
    )
    return _sin_codigo_para_proveedor(resultado)


@router.patch(
    "/{transaccion_id}/anular",
    response_model=TransaccionResponse,
    summary="Anular pago (solo proveedor)",
    description=(
        "El proveedor anula la transacción si la foto de la "
        "transferencia no es válida."
    ),
)
def anular(
    transaccion_id: int,
    data: TransaccionAnularRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    # Por nombre: en posicional, background_tasks aterrizaba en `motivo`.
    resultado = transaccion_service.anular(
        db,
        transaccion_id,
        current_user,
        proveedor.id,
        motivo=data.motivo,
        nota=data.nota,
        background_tasks=background_tasks,
    )
    return _sin_codigo_para_proveedor(resultado)


@router.patch(
    "/{transaccion_id}/entrega/estado",
    response_model=TransaccionResponse,
    summary="Actualizar estado de entrega (solo proveedor)",
    description=(
        "El proveedor avanza la entrega según la modalidad elegida "
        "(retiro o envío a domicilio)."
    ),
)
def update_entrega_estado(
    transaccion_id: int,
    data: EntregaEstadoUpdateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    resultado = entrega_service.update_estado_by_transaccion(
        db=db,
        transaccion_id=transaccion_id,
        proveedor_id=proveedor.id,
        nuevo_estado=data.estado,
        codigo_seguimiento=data.codigo_seguimiento,
        observaciones=data.observaciones,
        background_tasks=background_tasks,
    )
    return _sin_codigo_para_proveedor(resultado)


@router.patch(
    "/{transaccion_id}/entrega/confirmar",
    response_model=TransaccionResponse,
    summary="Confirmar entrega (solo cliente)",
    description=(
        "El cliente confirma la recepción del producto cuando el proveedor "
        "lo marcó como listo para retiro o en camino."
    ),
)
def confirmar_entrega(
    transaccion_id: int,
    data: EntregaConfirmRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    cliente = require_cliente_nivel1_aprobado(db, current_user)
    return entrega_service.confirmar_by_transaccion(
        db=db,
        transaccion_id=transaccion_id,
        cliente_id=cliente.id,
        codigo_confirmacion=data.codigo_confirmacion,
        background_tasks=background_tasks,
    )


@router.patch(
    "/{transaccion_id}/entrega/registrar",
    response_model=TransaccionResponse,
    summary="Registrar la entrega (solo proveedor)",
    description=(
        "El proveedor cierra la entrega ingresando el código que el cliente le "
        "muestra. Con código la entrega queda probada y el pedido se cierra "
        "solo al vencer la ventana de reclamo; sin código queda como "
        "declaración y requiere acción del cliente."
    ),
)
def registrar_entrega(
    transaccion_id: int,
    data: EntregaRegistroRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    proveedor = require_proveedor_nivel1_aprobado(db, current_user)
    resultado = entrega_service.registrar_entrega_por_proveedor(
        db=db,
        transaccion_id=transaccion_id,
        proveedor_id=proveedor.id,
        codigo_confirmacion=data.codigo_confirmacion,
        observaciones=data.observaciones,
        background_tasks=background_tasks,
    )
    return _sin_codigo_para_proveedor(resultado)


@router.post(
    "/{transaccion_id}/entrega/disputa",
    response_model=TransaccionResponse,
    summary="Reportar un problema con la entrega (solo cliente)",
    description=(
        "El cliente reclama sobre una entrega ya registrada. Congela el cierre "
        "automático mientras el reclamo esté abierto."
    ),
)
def abrir_disputa(
    transaccion_id: int,
    data: DisputaCreateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    cliente = get_client(db, current_user)
    return entrega_service.abrir_disputa(
        db=db,
        transaccion_id=transaccion_id,
        cliente_id=cliente.id,
        motivo=data.motivo,
        background_tasks=background_tasks,
    )


@router.post(
    "/{transaccion_id}/entrega/disputa/retirar",
    response_model=TransaccionResponse,
    summary="Retirar el reclamo (solo cliente)",
    description=(
        "El cliente da por resuelto su propio reclamo. La entrega vuelve a "
        "correr su ventana completa."
    ),
)
def retirar_disputa(
    transaccion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    cliente = get_client(db, current_user)
    return entrega_service.retirar_disputa(
        db=db, transaccion_id=transaccion_id, cliente_id=cliente.id
    )


@router.post(
    "/{transaccion_id}/entrega/disputa/resolver",
    response_model=TransaccionResponse,
    summary="Resolver un reclamo (soporte)",
    description=(
        "Soporte arbitra un reclamo abierto. A favor del proveedor el pedido "
        "se cierra; a favor del cliente la entrega queda cancelada y se "
        "registra la obligación de reembolso, que la plataforma no ejecuta "
        "porque no custodia el dinero."
    ),
)
def resolver_disputa(
    transaccion_id: int,
    data: DisputaResolucionRequest,
    current_user: Usuario = Depends(
        require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)
    ),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    return entrega_service.resolver_disputa(
        db=db,
        transaccion_id=transaccion_id,
        usuario_id=current_user.id,
        a_favor=data.a_favor,
        resolucion=data.resolucion,
    )


@router.get(
    "/orden/{orden_id}",
    response_model=TransaccionResponse,
    summary="Obtener transacción por orden/oferta",
)
def get_by_orden(
    orden_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    transaccion = transaccion_service.get_by_orden_for_user(db, orden_id, current_user)
    if transaccion_service.es_vista_como_proveedor(db, transaccion, current_user):
        return _sin_codigo_para_proveedor(transaccion)
    return transaccion


@router.get(
    "/{transaccion_id}",
    response_model=TransaccionResponse,
    summary="Obtener transacción por ID",
)
def get_by_id(
    transaccion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    transaccion = transaccion_service.get_by_id_for_user(db, transaccion_id, current_user)
    if transaccion_service.es_vista_como_proveedor(db, transaccion, current_user):
        return _sin_codigo_para_proveedor(transaccion)
    return transaccion


@router.get(
    "/cliente/{cliente_id}",
    response_model=PaginatedTransaccionResponse,
    summary="Listar transacciones por cliente (paginado)",
    description=(
        "Tanto el cliente como el proveedor pueden consultar "
        "las transacciones realizadas por un cliente, con paginación y filtros."
    ),
)
def get_by_cliente_id(
    cliente_id: int,
    page: int = Query(1, ge=1),
    limit: int = Query(10, ge=1, le=100),
    estado: EstadoTransaccionEnum | None = Query(None),
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    return transaccion_service.get_paginated_by_cliente_for_user(
        db=db,
        cliente_id=cliente_id,
        current_user=current_user,
        page=page,
        limit=limit,
        estado=estado,
        fecha_desde=fecha_desde,
        fecha_hasta=fecha_hasta,
    )


@router.get(
    "/proveedor/mis-pagos",
    response_model=PaginatedTransaccionResponse,
    summary="Listar mis pagos como proveedor (paginado)",
    description=(
        "El proveedor autenticado consulta las transacciones recibidas, "
        "con paginación y filtros opcionales."
    ),
)
def get_mis_pagos_proveedor(
    page: int = Query(1, ge=1),
    limit: int = Query(10, ge=1, le=100),
    estado: EstadoTransaccionEnum | None = Query(None),
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    proveedor = get_provider(db, current_user)
    return transaccion_service.get_paginated_by_proveedor(
        db, proveedor.id, page, limit, estado, fecha_desde, fecha_hasta
    )


@router.get(
    "/{transaccion_id}/imagen",
    response_class=Response,
    summary="Obtener imagen de transacción por ID",
    description=(
        "Devuelve los bytes del comprobante asociado a una transacción, con "
        "su propio Content-Type y un ETag para que el cliente revalide en vez "
        "de volver a bajarlo."
    ),
    responses={
        200: {"description": "Comprobante encontrado", "content": {"image/*": {}}},
        304: {"description": "El cliente ya tiene esta versión del comprobante"},
    },
)
def get_imagen_by_transaccion_id(
    transaccion_id: int,
    request: Request,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
) -> Response:
    transaccion = transaccion_service.get_by_id_for_user(db, transaccion_id, current_user)
    if not transaccion.imagen:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No se encontró una imagen asociada a esta transacción.",
        )
    return respuesta_imagen(
        transaccion.imagen.contenido, transaccion.imagen.mime_type, request
    )
