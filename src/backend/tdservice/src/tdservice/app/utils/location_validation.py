"""
Validación de cobertura geográfica para Tienda Bolsillo.

La restricción es parametrizable: "activo" en `parametros_sistema` (clave
"cobertura_cuenca") prende o apaga la validación sin deploy -- por ahora
está desactivada (el servicio acepta cualquier ubicación en el mundo,
ver migración 066), pero el radio queda configurado para reactivarla más
adelante sin perder el valor. El centro/radio/activo viven todos en esa
misma fila, editables desde el dashboard admin -- ver ParametroSistemaService.
"""

from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import LocationCoverageError
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.utils.distance import calculate_haversine_distance

# Fallback si el parametro no existe en DB (no debería pasar en un entorno
# migrado correctamente, pero la fila es editable/borrable desde el admin).
# "activo": False como default conservador -- sin el parametro en DB, más
# vale no restringir por error que bloquear registros/pedidos legítimos.
_DEFAULT_COBERTURA_CUENCA = {
    "lat": -2.8960,
    "lon": -79.0052,
    "radius_km": 25.0,
    "activo": False,
}

COVERAGE_ERROR_MESSAGE = (
    "Por el momento, Tienda Bolsillo solo opera en Cuenca, Ecuador. "
    "¡Próximamente estaremos disponibles en más ciudades! "
    "Tu ubicación está fuera del área de cobertura actual."
)


_PROVINCE_BOUNDS: dict[int, tuple[float, float, float, float]] = {
    1: (-3.65, -2.35, -79.85, -78.30),   # Azuay
    2: (-2.25, -1.10, -79.45, -78.80),   # Bolívar
    3: (-2.90, -2.15, -79.60, -78.55),   # Cañar
    4: (0.35, 1.25, -78.60, -77.30),     # Carchi
    5: (-1.35, -0.35, -79.35, -78.25),   # Cotopaxi
    6: (-2.65, -1.25, -79.20, -78.30),   # Chimborazo
    7: (-3.95, -2.95, -80.35, -79.25),   # El Oro
    8: (-0.25, 1.55, -80.35, -78.25),    # Esmeraldas
    9: (-3.20, -0.75, -80.80, -78.90),   # Guayas
    10: (-0.05, 0.90, -79.10, -77.70),   # Imbabura
    11: (-4.95, -3.25, -80.60, -78.95),  # Loja
    12: (-2.20, -0.45, -79.90, -79.05),  # Los Ríos
    13: (-1.95, 0.45, -81.20, -79.30),   # Manabí
    14: (-3.90, -1.35, -78.75, -76.60),  # Morona Santiago
    15: (-1.35, 0.15, -78.40, -77.10),   # Napo
    16: (-2.75, -1.00, -78.25, -75.40),  # Pastaza
    17: (-0.75, 0.45, -79.45, -77.70),   # Pichincha
    18: (-1.70, -1.00, -78.95, -78.05),  # Tungurahua
    19: (-5.15, -3.20, -79.55, -78.15),  # Zamora Chinchipe
    20: (-1.60, 1.90, -92.20, -89.00),   # Galápagos
    21: (-0.70, 0.70, -77.95, -75.10),   # Sucumbíos
    22: (-1.65, -0.10, -77.80, -75.15),  # Orellana
    23: (-0.85, 0.15, -79.75, -78.70),   # Santo Domingo de los Tsáchilas
    24: (-2.55, -1.55, -81.20, -80.15),  # Santa Elena
}


def validate_ecuador_geography(
    lat: float | None,
    lon: float | None,
    provincia_id: int | None = None,
) -> None:
    """Valida que las coordenadas pertenezcan a Ecuador y sean coherentes con la provincia seleccionada."""
    if lat is None or lon is None:
        return
    lat_f, lon_f = float(lat), float(lon)
    in_continental = (-5.20 <= lat_f <= 1.70) and (-81.25 <= lon_f <= -75.00)
    in_galapagos = (-1.65 <= lat_f <= 1.95) and (-92.25 <= lon_f <= -89.00)
    if not (in_continental or in_galapagos):
        raise LocationCoverageError(
            "Las coordenadas están fuera del territorio ecuatoriano."
        )
    if provincia_id is not None and provincia_id in _PROVINCE_BOUNDS:
        min_lat, max_lat, min_lon, max_lon = _PROVINCE_BOUNDS[provincia_id]
        if not (min_lat <= lat_f <= max_lat and min_lon <= lon_f <= max_lon):
            raise LocationCoverageError(
                "Las coordenadas seleccionadas en el mapa no corresponden a la provincia indicada."
            )


def validate_cuenca_coverage(db: Session, lat, lon) -> None:
    """
    Valida que las coordenadas estén dentro del radio de cobertura de Cuenca,
    si la restricción está activa.

    Args:
        db: Sesión activa de SQLAlchemy (para leer el parametro de cobertura).
        lat: Latitud del punto a validar.
        lon: Longitud del punto a validar.

    Raises:
        LocationCoverageError: Si la restricción está activa y las
            coordenadas están fuera del área de cobertura.
    """
    cobertura = get_valor(db, "cobertura_cuenca", _DEFAULT_COBERTURA_CUENCA)
    if not cobertura.get("activo", False):
        return
    distance = calculate_haversine_distance(
        cobertura["lat"], cobertura["lon"], lat, lon
    )
    if distance is None or distance > cobertura["radius_km"]:
        raise LocationCoverageError(COVERAGE_ERROR_MESSAGE)
