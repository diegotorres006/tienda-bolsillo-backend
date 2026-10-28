"""
moderacion.py — Reportar y bloquear usuarios dentro de un chat.

Guideline 1.2 de Apple (Safety / User Generated Content): las apps con
mensajería libre entre usuarios necesitan una forma de reportar contenido
abusivo y de bloquear a otro usuario. No hay servicio dedicado (sigue el
mismo patrón simple que cumplimiento.py): el router llama directo al
repositorio.
"""

from datetime import datetime
from typing import Literal, NamedTuple

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import get_current_user, require_permission
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.chat_repository import get_conversacion_by_id
from tdservice.app.repository.moderacion_repository import (
    create_bloqueo,
    create_reporte,
    delete_bloqueo,
    get_bloqueo,
    list_bloqueados,
    list_reportes,
)
from tdservice.app.repository.transaccion_repository import (
    get_transaccion_en_curso_entre,
)

router = APIRouter(prefix="/moderacion", tags=["Moderación"])

MotivoReporte = Literal[
    "ACOSO_O_LENGUAJE_ABUSIVO",
    "ESTAFA_O_FRAUDE",
    "CONTENIDO_INAPROPIADO",
    "SPAM",
    "OTRO",
]


class _Contraparte(NamedTuple):
    usuario_id: int
    conversacion_id: int
    cliente_id: int
    proveedor_id: int


def _resolver_contraparte(
    db: Session, conversacion_id: int, current_user: Usuario
) -> _Contraparte:
    """Valida que el usuario es parte de la conversación y devuelve quién es
    la contraparte, más las dos puntas (cliente/proveedor) de la conversación
    para poder buscar la transacción que las une."""
    conv = get_conversacion_by_id(db, conversacion_id)
    if not conv:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="Conversación no encontrada"
        )

    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if cliente and conv.cliente_id == cliente.id:
        contraparte_usuario_id = conv.proveedor.usuario_id
    else:
        proveedor = db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()
        if not (proveedor and conv.proveedor_id == proveedor.id):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No eres participante de esta conversación",
            )
        contraparte_usuario_id = conv.cliente.usuario_id

    return _Contraparte(
        usuario_id=contraparte_usuario_id,
        conversacion_id=conv.id,
        cliente_id=conv.cliente_id,
        proveedor_id=conv.proveedor_id,
    )


class BloqueoEstadoResponse(BaseModel):
    bloqueado_por_mi: bool
    me_bloqueo: bool
    # Hay un pago o una entrega sin cerrar con esta contraparte: bloquear sigue
    # siendo inmediato, pero exige motivo y deja un caso para la mesa de ayuda.
    bloqueo_requiere_motivo: bool = False


class UsuarioBloqueadoResponse(BaseModel):
    usuario_id: int
    conversacion_id: int | None
    created_at: datetime


class BloquearRequest(BaseModel):
    """Opcional: solo es obligatorio cuando hay una transacción en curso."""

    motivo: MotivoReporte | None = None
    descripcion: str | None = Field(default=None, max_length=1000)


class ReportarRequest(BaseModel):
    motivo: MotivoReporte
    descripcion: str | None = Field(default=None, max_length=1000)


class ReporteResponse(BaseModel):
    id: int
    reportante_usuario_id: int
    reportado_usuario_id: int
    conversacion_id: int | None
    # La transacción que estaba en curso entre las dos partes, si la había.
    transaccion_id: int | None
    motivo: str
    descripcion: str | None
    # REPORTE (a mano) | BLOQUEO_EN_TRANSACCION (generado al bloquear)
    origen: str
    created_at: datetime


def _reporte_response(r) -> ReporteResponse:
    return ReporteResponse(
        id=r.id,
        reportante_usuario_id=r.reportante_usuario_id,
        reportado_usuario_id=r.reportado_usuario_id,
        conversacion_id=r.conversacion_id,
        transaccion_id=r.transaccion_id,
        motivo=r.motivo,
        descripcion=r.descripcion,
        origen=r.origen,
        created_at=r.created_at,
    )


@router.get(
    "/conversaciones/{conversacion_id}/estado",
    response_model=BloqueoEstadoResponse,
    summary="Estado de bloqueo con la contraparte de una conversación",
)
def estado_bloqueo(
    conversacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    c = _resolver_contraparte(db, conversacion_id, current_user)
    bloqueado_por_mi = get_bloqueo(db, current_user.id, c.usuario_id) is not None
    return BloqueoEstadoResponse(
        bloqueado_por_mi=bloqueado_por_mi,
        me_bloqueo=get_bloqueo(db, c.usuario_id, current_user.id) is not None,
        bloqueo_requiere_motivo=(
            not bloqueado_por_mi
            and get_transaccion_en_curso_entre(db, c.cliente_id, c.proveedor_id)
            is not None
        ),
    )


@router.post(
    "/conversaciones/{conversacion_id}/bloquear",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Bloquear a la contraparte de una conversación",
    description=(
        "Ninguna de las dos partes puede volver a enviar mensajes a la otra "
        "en ninguna conversación mientras el bloqueo esté activo. Es "
        "inmediato, pero si hay un pago pendiente o una entrega sin cerrar "
        "entre las dos partes exige `motivo` y deja un caso en la mesa de "
        "ayuda (`origen = BLOQUEO_EN_TRANSACCION`): bloquear no puede ser una "
        "forma silenciosa de escapar de un pedido en curso."
    ),
)
def bloquear(
    conversacion_id: int,
    payload: BloquearRequest | None = None,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    c = _resolver_contraparte(db, conversacion_id, current_user)

    # Ya bloqueado: idempotente, sin abrir otro caso por el mismo bloqueo.
    if get_bloqueo(db, current_user.id, c.usuario_id) is not None:
        return

    transaccion = get_transaccion_en_curso_entre(db, c.cliente_id, c.proveedor_id)
    if transaccion is not None:
        if payload is None or payload.motivo is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=(
                    "Hay un pedido en curso con este usuario. Indica el motivo "
                    "del bloqueo para que soporte pueda revisarlo."
                ),
            )
        # El caso se crea antes que el bloqueo: si algo falla en el medio no
        # queda un bloqueo sin rastro, que es justamente el hueco a cerrar.
        create_reporte(
            db,
            reportante_usuario_id=current_user.id,
            reportado_usuario_id=c.usuario_id,
            conversacion_id=c.conversacion_id,
            motivo=payload.motivo,
            descripcion=payload.descripcion,
            transaccion_id=transaccion.id,
            origen="BLOQUEO_EN_TRANSACCION",
        )

    create_bloqueo(db, current_user.id, c.usuario_id, c.conversacion_id)


@router.post(
    "/conversaciones/{conversacion_id}/desbloquear",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Deshacer un bloqueo propio sobre la contraparte",
    description=(
        "No cierra el caso de mesa de ayuda que haya generado el bloqueo: "
        "sigue abierto hasta que soporte lo resuelva."
    ),
)
def desbloquear(
    conversacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    c = _resolver_contraparte(db, conversacion_id, current_user)
    delete_bloqueo(db, current_user.id, c.usuario_id)


@router.get(
    "/bloqueados",
    response_model=list[UsuarioBloqueadoResponse],
    summary="Usuarios que bloqueé",
)
def bloqueados(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return [
        UsuarioBloqueadoResponse(
            usuario_id=b.bloqueado_usuario_id,
            conversacion_id=b.conversacion_id,
            created_at=b.created_at,
        )
        for b in list_bloqueados(db, current_user.id)
    ]


@router.post(
    "/conversaciones/{conversacion_id}/reportar",
    status_code=status.HTTP_201_CREATED,
    response_model=ReporteResponse,
    summary="Reportar a la contraparte de una conversación",
)
def reportar(
    conversacion_id: int,
    payload: ReportarRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    c = _resolver_contraparte(db, conversacion_id, current_user)
    transaccion = get_transaccion_en_curso_entre(db, c.cliente_id, c.proveedor_id)
    reporte = create_reporte(
        db,
        reportante_usuario_id=current_user.id,
        reportado_usuario_id=c.usuario_id,
        conversacion_id=c.conversacion_id,
        motivo=payload.motivo,
        descripcion=payload.descripcion,
        transaccion_id=transaccion.id if transaccion else None,
    )
    return _reporte_response(reporte)


@router.get(
    "/reportes",
    response_model=list[ReporteResponse],
    summary="Reportes y bloqueos con pedido en curso, pendientes de revisión (mesa de ayuda)",
)
def reportes(
    current_user: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.LISTAR)),
    db: Session = Depends(get_db),
):
    return [_reporte_response(r) for r in list_reportes(db)]
