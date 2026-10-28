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
