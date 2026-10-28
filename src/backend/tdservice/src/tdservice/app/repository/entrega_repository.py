
from sqlalchemy import func
from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import EstadoEntregaEnum, EstadoTransaccionEnum
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.utils.pagination import paginate


def create(db: Session, entrega: Entrega, commit: bool = True) -> Entrega:
    db.add(entrega)
    if commit:
        db.commit()
        db.refresh(entrega)
    else:
        db.flush()
    return entrega


def get_by_id(db: Session, entrega_id: int) -> Entrega | None:
    return db.query(Entrega).filter(Entrega.id == entrega_id).first()


def get_by_transaccion_id(db: Session, transaccion_id: int) -> Entrega | None:
    return (
        db.query(Entrega)
        .filter(Entrega.transaccion_id == transaccion_id)
        .first()
    )


def update(db: Session, entrega: Entrega, commit: bool = True) -> Entrega:
    if commit:
        db.commit()
        db.refresh(entrega)
    else:
        db.flush()
    return entrega


def _delivery_list_query(db: Session):
    sort_at = _delivery_list_sort_expression().label("sort_at")
    updated_at = func.coalesce(Entrega.updated_at, Transaccion.updated_at).label(
        "updated_at"
    )

    return (
        db.query(
            Entrega.id.label("entrega_id"),
            Transaccion.id.label("transaccion_id"),
            Transaccion.orden_id.label("orden_id"),
            Solicitud.titulo.label("solicitud_titulo"),
            Solicitud.descripcion.label("solicitud_descripcion"),
            Solicitud.created_at.label("solicitud_created_at"),
            Transaccion.cliente_id.label("cliente_id"),
            Cliente.primer_nombre.label("cliente_primer_nombre"),
            Cliente.apellido_paterno.label("cliente_apellido_paterno"),
            Cliente.codigo_cliente.label("cliente_codigo"),
            Transaccion.proveedor_id.label("proveedor_id"),
            Proveedor.nombre_comercial.label("proveedor_nombre_comercial"),
            Proveedor.razon_social.label("proveedor_razon_social"),
            Proveedor.primer_nombre_representante.label(
                "proveedor_primer_nombre_representante"
            ),
            Proveedor.apellido_paterno_representante.label(
                "proveedor_apellido_paterno_representante"
            ),
            Proveedor.codigo_proveedor.label("proveedor_codigo"),
            Transaccion.estado.label("estado_transaccion"),
            Transaccion.monto_total.label("monto_total"),
            Transaccion.metodo_pago.label("metodo_pago"),
            Entrega.metodo_entrega.label("metodo_entrega"),
            Entrega.estado_entrega.label("estado_entrega"),
            Entrega.codigo_seguimiento.label("codigo_seguimiento"),
            Entrega.codigo_confirmacion.label("codigo_confirmacion"),
            sort_at,
            updated_at,
        )
        .join(Transaccion, Entrega.transaccion_id == Transaccion.id)
        .outerjoin(Oferta, Transaccion.orden_id == Oferta.id)
        .outerjoin(Solicitud, Oferta.solicitud_id == Solicitud.id)
        .outerjoin(Cliente, Transaccion.cliente_id == Cliente.id)
        .outerjoin(Proveedor, Transaccion.proveedor_id == Proveedor.id)
    )


def _delivery_list_sort_expression():
    return func.coalesce(
        Entrega.updated_at,
        Transaccion.updated_at,
        Entrega.created_at,
        Transaccion.created_at,
    )


def _apply_delivery_list_filters(
    query,
    *,
    estado_entrega: EstadoEntregaEnum | None = None,
    estado_transaccion: EstadoTransaccionEnum | None = None,
    solo_activas: bool = False,
):
    if estado_entrega is not None:
        query = query.filter(Entrega.estado_entrega == estado_entrega)
    if estado_transaccion is not None:
        query = query.filter(Transaccion.estado == estado_transaccion)
    if solo_activas:
        query = query.filter(
            Entrega.estado_entrega.notin_(
                [EstadoEntregaEnum.COMPLETADA, EstadoEntregaEnum.CANCELADA]
            ),
            Transaccion.estado != EstadoTransaccionEnum.CANCELADO,
        )
    return query


def get_paginated_delivery_list_by_cliente_id(
    db: Session,
    cliente_id: int,
    page: int,
    limit: int,
    estado_entrega: EstadoEntregaEnum | None = None,
    estado_transaccion: EstadoTransaccionEnum | None = None,
    solo_activas: bool = False,
):
    query = _delivery_list_query(db).filter(Transaccion.cliente_id == cliente_id)
    query = _apply_delivery_list_filters(
        query,
        estado_entrega=estado_entrega,
        estado_transaccion=estado_transaccion,
        solo_activas=solo_activas,
    )
    return paginate(
        query.order_by(_delivery_list_sort_expression().desc(), Transaccion.id.desc()),
        page,
        limit,
    )


def get_paginated_delivery_list_by_proveedor_id(
    db: Session,
    proveedor_id: int,
    page: int,
    limit: int,
    estado_entrega: EstadoEntregaEnum | None = None,
    estado_transaccion: EstadoTransaccionEnum | None = None,
    solo_activas: bool = False,
):
    query = _delivery_list_query(db).filter(Transaccion.proveedor_id == proveedor_id)
    query = _apply_delivery_list_filters(
        query,
        estado_entrega=estado_entrega,
        estado_transaccion=estado_transaccion,
        solo_activas=solo_activas,
    )
    return paginate(
        query.order_by(_delivery_list_sort_expression().desc(), Transaccion.id.desc()),
        page,
        limit,
    )
