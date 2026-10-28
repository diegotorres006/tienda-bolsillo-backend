"""
soporte.py — Mesa de ayuda.

Las disputas de entrega y las obligaciones de devolución se venían
registrando sin que existiera ninguna pantalla para atenderlas: solo se
resolvían llamando la API a mano. Esta es esa cola.

Los casos de pago escalados -- reintentos agotados y SLA de validación
vencido -- entrarán a esta misma lista cuando existan.
"""

from datetime import datetime

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import require_permission
from tdservice.app.models.enums import EstadoEntregaEnum
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.cliente_repository import get_cliente_by_id
from tdservice.app.repository.entrega_repository import update as update_entrega
from tdservice.app.repository.proveedor_repository import get_proveedor_by_id
from tdservice.app.repository.soporte_repository import (
    get_casos_abiertos,
    get_pagos_escalados,
)
from tdservice.app.services.interfaces.transaccion_service import ITransaccionService
from tdservice.app.services.transaccion_service import get_transaccion_service

router = APIRouter(prefix="/soporte", tags=["Mesa de ayuda"])


class CasoSoporteResponse(BaseModel):
    """Un caso pendiente de atención humana."""

    # RECLAMO: el cliente reclamó y hay que resolverlo.
    # REEMBOLSO: ya se resolvió a su favor y falta confirmar la devolución.
    tipo: str
    transaccion_id: int
    orden_id: int | None = None
    cliente: str | None = None
    proveedor: str | None = None
    monto_total: float
    motivo: str | None = None
    # Null en los casos de pago: todavía no hay entrega.
    estado_entrega: EstadoEntregaEnum | None = None
    intentos_comprobante: int = 0
    actualizado: datetime | None = None


class ReembolsoConfirmadoResponse(BaseModel):
    transaccion_id: int
    requiere_reembolso: bool


@router.get(
    "/casos",
    response_model=list[CasoSoporteResponse],
    summary="Casos abiertos de la mesa de ayuda",
    description=(
        "Reclamos de entrega sin resolver y devoluciones registradas que "
        "todavía no se confirmaron."
    ),
)
def listar_casos(
    current_user: Usuario = Depends(
        require_permission("mesa_ayuda", AccionCLAD.LISTAR)
    ),
    db: Session = Depends(get_db),
) -> list[CasoSoporteResponse]:
    casos: list[CasoSoporteResponse] = []

    for entrega in get_casos_abiertos(db):
        transaccion = entrega.transaccion
        if transaccion is None:
            continue

        cliente = get_cliente_by_id(db, transaccion.cliente_id)
        proveedor = get_proveedor_by_id(db, transaccion.proveedor_id)

        casos.append(
            CasoSoporteResponse(
                tipo="RECLAMO"
                if entrega.estado_entrega == EstadoEntregaEnum.EN_DISPUTA
                else "REEMBOLSO",
                transaccion_id=transaccion.id,
                orden_id=transaccion.orden_id,
                cliente=getattr(cliente, "codigo_cliente", None)
                if cliente
                else None,
                proveedor=(
                    proveedor.nombre_comercial or proveedor.razon_social
                    if proveedor
                    else None
                ),
                monto_total=float(transaccion.monto_total or 0),
                motivo=entrega.motivo_disputa or entrega.resolucion_disputa,
                estado_entrega=entrega.estado_entrega,
                actualizado=entrega.updated_at,
            )
        )

    for transaccion in get_pagos_escalados(db):
        cliente = get_cliente_by_id(db, transaccion.cliente_id)
        proveedor = get_proveedor_by_id(db, transaccion.proveedor_id)
        casos.append(
            CasoSoporteResponse(
                tipo="PAGO",
                transaccion_id=transaccion.id,
                orden_id=transaccion.orden_id,
                cliente=getattr(cliente, "codigo_cliente", None) if cliente else None,
                proveedor=(
                    proveedor.nombre_comercial or proveedor.razon_social
                    if proveedor
                    else None
                ),
                monto_total=float(transaccion.monto_total or 0),
                motivo=(
                    "El comprobante lleva demasiado sin revisar"
                    if transaccion.intentos_comprobante
                    and transaccion.fecha_limite_validacion
                    else "Se agotaron los intentos de comprobante"
                ),
                intentos_comprobante=transaccion.intentos_comprobante or 0,
                actualizado=transaccion.updated_at,
            )
        )

    return casos


@router.post(
    "/casos/{transaccion_id}/reembolso-confirmado",
    response_model=ReembolsoConfirmadoResponse,
    summary="Confirmar que la devolución se ejecutó",
    description=(
        "Cierra la obligación de devolución. La plataforma no mueve el dinero "
        "mientras no lo custodie, así que soporte confirma que el negocio ya "
        "devolvió y el caso sale de la cola."
    ),
)
def confirmar_reembolso(
    transaccion_id: int,
    current_user: Usuario = Depends(
        require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)
    ),
    db: Session = Depends(get_db),
) -> ReembolsoConfirmadoResponse:
    from fastapi import status as http_status

    from tdservice.app.core.exceptions import BussinesException
    from tdservice.app.repository.transaccion_repository import get_by_id

    transaccion = get_by_id(db, transaccion_id)
    if transaccion is None or transaccion.entrega is None:
        raise BussinesException(
            detail="Transacción o entrega no encontrada",
            status_code=http_status.HTTP_404_NOT_FOUND,
        )

    entrega = transaccion.entrega
    entrega.requiere_reembolso = False
    update_entrega(db, entrega, commit=False)
    db.commit()

    return ReembolsoConfirmadoResponse(
        transaccion_id=transaccion.id, requiere_reembolso=False
    )


@router.post(
    "/casos/{transaccion_id}/intento-extra",
    summary="Conceder un intento más (③)",
    description=(
        "Devuelve el caso a las partes con un comprobante adicional y el "
        "reloj de validación de cero. Evita que el límite sea una guillotina "
        "cuando el problema era una foto borrosa."
    ),
)
def conceder_intento_extra(
    transaccion_id: int,
    current_user: Usuario = Depends(
        require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)
    ),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    tx = transaccion_service.conceder_intento_extra(db, transaccion_id)
    return {"transaccion_id": tx.id, "intentos_comprobante": tx.intentos_comprobante}


@router.post(
    "/casos/{transaccion_id}/cerrar",
    summary="Cerrar el caso sin cambiar el pago (①)",
    description=(
        "Saca el pago de la cola cuando soporte lo resolvió por fuera: el "
        "negocio reconoció el cobro o las partes se pusieron de acuerdo. La "
        "plataforma no puede ver la cuenta bancaria, así que registra lo que "
        "se acordó en vez de declararlo por su cuenta."
    ),
)
def cerrar_caso(
    transaccion_id: int,
    current_user: Usuario = Depends(
        require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)
    ),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    tx = transaccion_service.cerrar_caso_soporte(db, transaccion_id)
    return {"transaccion_id": tx.id, "requiere_soporte": tx.requiere_soporte}


class LiberarPedidoRequest(BaseModel):
    resolucion: str


@router.post(
    "/casos/{transaccion_id}/liberar",
    summary="Dar el pago por no realizado y liberar el pedido (②)",
    description=(
        "Cancela el pago y devuelve el pedido al cliente. No registra "
        "devolución: si el pago nunca se acreditó, el dinero no salió de su "
        "cuenta, y la plataforma no lo tuvo en ningún momento."
    ),
)
def liberar_pedido(
    transaccion_id: int,
    data: LiberarPedidoRequest,
    current_user: Usuario = Depends(
        require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)
    ),
    db: Session = Depends(get_db),
    transaccion_service: ITransaccionService = Depends(get_transaccion_service),
):
    tx = transaccion_service.liberar_pedido_por_soporte(
        db, transaccion_id, data.resolucion
    )
    return {"transaccion_id": tx.id, "estado": tx.estado.value}
