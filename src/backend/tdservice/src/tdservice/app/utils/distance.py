"""
Utilidades para cálculo de distancias geográficas.

Implementa la fórmula de Haversine para calcular la distancia
en línea recta entre dos puntos geográficos usando coordenadas
de latitud y longitud.
"""

from decimal import Decimal
from math import atan2, cos, radians, sin, sqrt

RADIO_TIERRA_KM = 6371.0


def calculate_haversine_distance(
    lat1: Decimal | float | None,
    lon1: Decimal | float | None,
    lat2: Decimal | float | None,
    lon2: Decimal | float | None,
) -> float | None:
    """
    Calcula la distancia en kilómetros entre dos puntos geográficos
    usando la fórmula de Haversine.

    La fórmula de Haversine determina la distancia del círculo máximo
    entre dos puntos en una esfera dadas sus longitudes y latitudes.

    Args:
        lat1: Latitud del primer punto (grados decimales)
        lon1: Longitud del primer punto (grados decimales)
        lat2: Latitud del segundo punto (grados decimales)
        lon2: Longitud del segundo punto (grados decimales)

    Returns:
        Distancia en kilómetros entre los dos puntos.
        Retorna None si alguna coordenada es None o inválida.

    Example:
        >>> calculate_haversine_distance(-0.1807, -78.4678, -0.2295, -78.5243)
        7.84  # km aproximadamente (Quito centro a Quito sur)
    """
    if lat1 is None or lon1 is None or lat2 is None or lon2 is None:
        return None

    try:
        lat1_f = float(lat1)
        lon1_f = float(lon1)
        lat2_f = float(lat2)
        lon2_f = float(lon2)

        lat1_rad = radians(lat1_f)
        lon1_rad = radians(lon1_f)
        lat2_rad = radians(lat2_f)
        lon2_rad = radians(lon2_f)

        delta_lat = lat2_rad - lat1_rad
        delta_lon = lon2_rad - lon1_rad

        a = (
            sin(delta_lat / 2) ** 2
            + cos(lat1_rad) * cos(lat2_rad) * sin(delta_lon / 2) ** 2
        )
        c = 2 * atan2(sqrt(a), sqrt(1 - a))

        distance = RADIO_TIERRA_KM * c

        return round(distance, 2)

    except (ValueError, TypeError):
        return None
