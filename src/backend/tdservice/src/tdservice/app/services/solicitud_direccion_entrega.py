"""Destino de entrega de una solicitud.

La fuente de verdad es el snapshot del propio pedido (coordenada +
referencia + calles opcionales), no la dirección de la libreta: editar una
dirección guardada no debe reubicar pedidos ya publicados ni cambiar el
destino de una entrega en curso.

`clientes_direcciones` solo actúa de respaldo para pedidos anteriores a la
migración 078 cuyo backfill no encontró de dónde copiar.
"""

from tdservice.app.models.ClienteDireccion import ClienteDireccion
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.schemas.response.solicitud import SolicitudDireccionEntregaSchema


def _nombre(entidad) -> str:
    return entidad.nombre if entidad else ""


def _schema_from_cliente_direccion(d: ClienteDireccion) -> SolicitudDireccionEntregaSchema:
    return SolicitudDireccionEntregaSchema(
        id=d.id,
        provincia_id=d.provincia_id,
        provincia_nombre=_nombre(d.provincia),
        canton_id=d.canton_id,
        canton_nombre=_nombre(d.canton),
        parroquia_id=d.parroquia_id,
        parroquia_nombre=_nombre(d.parroquia),
        calle_principal=d.calle_principal,
        calle_secundaria=d.calle_secundaria,
        numero_casa=d.numero_casa,
        referencia=d.referencia,
    )


def build_solicitud_direccion_entrega_schema(
    solicitud: Solicitud,
) -> SolicitudDireccionEntregaSchema | None:
    """Destino del pedido, o None si no hay ni snapshot ni dirección vinculada."""
    if solicitud.referencia_entrega:
        canton = solicitud.canton if solicitud.canton_id else None
        provincia = canton.provincia if canton else None
        return SolicitudDireccionEntregaSchema(
            id=solicitud.cliente_direccion_id,
            provincia_id=provincia.id if provincia else None,
            provincia_nombre=_nombre(provincia),
            canton_id=solicitud.canton_id,
            canton_nombre=_nombre(canton),
            calle_principal=solicitud.calle_principal,
            calle_secundaria=solicitud.calle_secundaria,
            numero_casa=solicitud.numero_casa,
            referencia=solicitud.referencia_entrega,
        )

    if solicitud.cliente_direccion is None:
        return None
    return _schema_from_cliente_direccion(solicitud.cliente_direccion)


def build_schema_from_proveedor_direccion(d: Direccion) -> SolicitudDireccionEntregaSchema:
    """Mapea fila `direcciones` del local a la misma forma que en respuestas de solicitud."""
    return SolicitudDireccionEntregaSchema(
        id=d.id,
        provincia_id=d.provincia_id,
        provincia_nombre=_nombre(d.provincia),
        canton_id=d.canton_id,
        canton_nombre=_nombre(d.canton),
        parroquia_id=d.parroquia_id,
        parroquia_nombre=_nombre(d.parroquia),
        calle_principal=(d.avenida_principal or "").strip() or None,
        calle_secundaria=(d.avenida_secundaria or "").strip() or None,
        numero_casa=(d.numero_casa or "").strip() or None,
        referencia=d.referencia or "",
    )
