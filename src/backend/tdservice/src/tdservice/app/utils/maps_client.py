"""
Cliente para Google Routes API.

Calcula la distancia real por carretera (modo DRIVE) entre dos coordenadas GPS.
Retorna None ante cualquier fallo para no interrumpir el flujo principal.
"""

import logging

import requests

logger = logging.getLogger(__name__)
logger.setLevel(logging.INFO)

_ROUTES_URL = "https://routes.googleapis.com/directions/v2:computeRoutes"


def get_road_distance_km(
    lat1: float,
    lon1: float,
    lat2: float,
    lon2: float,
    api_key: str,
    timeout: int = 5,
) -> float | None:
    """
    Calcula la distancia por carretera en kilómetros usando Google Routes API.

    Retorna None si la API falla, no responde, o no hay ruta disponible.
    """
    if not api_key:
        logger.warning("get_road_distance_km: api_key está vacía, abortando.")
        return None

    try:
        response = requests.post(
            _ROUTES_URL,
            headers={
                "Content-Type": "application/json",
                "X-Goog-Api-Key": api_key,
                "X-Goog-FieldMask": "routes.distanceMeters",
            },
            json={
                "origin": {"location": {"latLng": {"latitude": lat1, "longitude": lon1}}},
                "destination": {"location": {"latLng": {"latitude": lat2, "longitude": lon2}}},
                "travelMode": "DRIVE",
            },
            timeout=timeout,
        )
        response.raise_for_status()
        data = response.json()

        routes = data.get("routes")
        if not routes:
            logger.warning(
                "Routes API sin rutas: origen=(%s,%s) destino=(%s,%s) — respuesta: %s",
                lat1, lon1, lat2, lon2, data,
            )
            return None

        metros = routes[0].get("distanceMeters")
        if metros is None:
            logger.warning("Routes API: distanceMeters ausente — respuesta: %s", data)
            return None

        km = round(metros / 1000, 3)
        logger.info(
            "Routes API: origen=(%s,%s) destino=(%s,%s) → %s km",
            lat1, lon1, lat2, lon2, km,
        )
        return km

    except Exception as exc:
        logger.warning("Google Routes API falló: %s", exc)

    return None
