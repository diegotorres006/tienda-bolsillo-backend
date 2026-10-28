"""
local_info.py — Resolver la dirección activa de un local.

Extraído de `OfferService` (donde vivía duplicado en 8 sitios) para
reusarlo también desde `LocalProveedor.direccion_activa` (HU-2: la
dirección del negocio tiene que quedar visible para el cliente en todo
momento, no solo al comparar ofertas — ver documentacion/
Bloque 5 - Comunicacion y Logistica/hu_bloqueo_no_evade_transaccion_activa.md).

Solo lógica sobre modelos (Direccion, LocalProveedor) — a propósito no
importa nada de `schemas/`, para poder usarse desde `models/` sin invertir
la dirección de dependencia (Router -> Service -> Repository -> Model).
"""

from typing import TYPE_CHECKING

from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.enums import EstadoDireccionEnum

if TYPE_CHECKING:
    from tdservice.app.models.Proveedor import LocalProveedor


def get_active_local_address(local: "LocalProveedor | None") -> Direccion | None:
    """Dirección principal activa del local, o la primera activa si no hay
    ninguna marcada como principal."""
    if not local or not getattr(local, "direcciones", None):
        return None

    for direccion in local.direcciones:
        if direccion.es_principal and direccion.estado == EstadoDireccionEnum.ACTIVO:
            return direccion

    for direccion in local.direcciones:
        if direccion.estado == EstadoDireccionEnum.ACTIVO:
            return direccion

    return None


def build_address_summary(direccion: Direccion | None) -> str | None:
    if direccion is None:
        return None

    parts = [
        direccion.avenida_principal,
        direccion.avenida_secundaria,
        direccion.numero_casa,
        direccion.referencia,
    ]
    summary = ", ".join(str(part).strip() for part in parts if part)
    return summary or None
