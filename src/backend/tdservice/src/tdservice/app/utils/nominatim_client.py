"""Cliente de reverse geocoding (Nominatim / OpenStreetMap).

Traduce una coordenada a nombres de división territorial. Retorna None ante
cualquier fallo: el dato es un enriquecimiento, nunca un requisito para
guardar una dirección o publicar un pedido.

Nota operativa: apunta al servidor público de OSM, que exige User-Agent
identificable y limita a ~1 req/s. Sirve para el volumen actual (una
llamada por dirección nueva o pedido publicado, en segundo plano), pero es
la misma dependencia de infraestructura que los tiles del mapa.
"""

import logging

import requests

logger = logging.getLogger(__name__)

_REVERSE_URL = "https://nominatim.openstreetmap.org/reverse"
_USER_AGENT = "TiendaBolsillo/1.0 (soporte@tiendabolsillo.com)"

# Nominatim reparte el nombre del cantón/parroquia entre claves distintas
# según cómo esté mapeada la zona en OSM; se prueban en orden de preferencia.
_CLAVES_PROVINCIA = ("state", "province", "region")
_CLAVES_CANTON = ("county", "city", "town", "municipality")
_CLAVES_PARROQUIA = ("city_district", "suburb", "village", "neighbourhood")


def _primera_clave(address: dict, claves: tuple[str, ...]) -> str | None:
    for clave in claves:
        valor = address.get(clave)
        if valor:
            return str(valor)
    return None


def reverse_geocode(
    lat: float, lon: float, timeout: int = 5
) -> tuple[str | None, str | None, str | None] | None:
    """Resuelve una coordenada a (provincia, cantón, parroquia) por nombre.

    Returns:
        Tupla de nombres (cualquiera puede ser None), o None si la consulta
        falló por completo.
    """
    try:
        response = requests.get(
            _REVERSE_URL,
            params={
                "lat": lat,
                "lon": lon,
                "format": "jsonv2",
                "zoom": 14,
                "addressdetails": 1,
                "accept-language": "es",
            },
            headers={"User-Agent": _USER_AGENT},
            timeout=timeout,
        )
        response.raise_for_status()
        address = response.json().get("address") or {}
    except Exception as exc:
        logger.warning("Reverse geocoding falló para (%s,%s): %s", lat, lon, exc)
        return None

    return (
        _primera_clave(address, _CLAVES_PROVINCIA),
        _primera_clave(address, _CLAVES_CANTON),
        _primera_clave(address, _CLAVES_PARROQUIA),
    )
