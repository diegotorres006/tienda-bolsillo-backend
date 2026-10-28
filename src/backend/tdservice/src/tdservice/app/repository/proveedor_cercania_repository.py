"""Cercanía entre pedidos y proveedores, en los dos sentidos.

La ubicación del pedido —marcada por el cliente en el mapa, no tomada del
GPS del equipo— es el epicentro. Desde ahí se resuelven dos preguntas
distintas con la misma regla:

    pedido -> proveedores   a quién le aviso (push y WebSocket)
    proveedor -> pedidos    qué le muestro en su listado

Sin PostGIS, ambas se resuelven en dos tiempos: un bounding box que usa
índice y el haversine exacto sobre ese subconjunto ya reducido. Los dos
tiempos viven en SQL: el listado del proveedor necesita el haversine dentro
del WHERE, porque filtrar después del LIMIT/OFFSET rompería el conteo y
saltearía pedidos entre páginas.
"""

from decimal import Decimal
from math import cos, pi, radians

from sqlalchemy import Float, and_, false, func, or_
from sqlalchemy.orm import Session
from sqlalchemy.sql.elements import ColumnElement

from tdservice.app.models.Categoria import ProveedorCategoria
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.enums import (
    EstadoDireccionEnum,
    EstadoLocalEnum,
    EstadoUsuarioEnum,
)
from tdservice.app.models.Proveedor import LocalProveedor, Proveedor
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.parametro_sistema_repository import get_valor

_RADIO_TIERRA_KM = 6371.0
# Derivado del mismo radio que usa el haversine, no del valor elipsoidal
# (111.32): con una constante más grande el box queda MÁS CHICO que el círculo
# y descarta puntos que el haversine sí aceptaría. El recorte previo solo puede
# errar hacia afuera.
_KM_POR_GRADO_LAT = _RADIO_TIERRA_KM * pi / 180
# Colchón para que el redondeo en coma flotante tampoco muerda el borde.
_MARGEN_BOX = 1.001


def _bounding_box(
    lat: float, lon: float, radio_km: float
) -> tuple[float, float, float, float]:
    radio_box = radio_km * _MARGEN_BOX
    delta_lat = radio_box / _KM_POR_GRADO_LAT
    # Cerca de los polos un grado de longitud vale muchos menos km. Se toma el
    # borde más alejado del ecuador, donde el grado es más corto y el delta que
    # hace falta es mayor. El piso protege de una división por ~0.
    lat_extrema = max(abs(lat - delta_lat), abs(lat + delta_lat))
    km_por_grado_lon = max(_KM_POR_GRADO_LAT * cos(radians(lat_extrema)), 0.1)
    delta_lon = radio_box / km_por_grado_lon
    return lat - delta_lat, lat + delta_lat, lon - delta_lon, lon + delta_lon


def _haversine_km(lat_col, lon_col, lat: float, lon: float):
    """Distancia en km entre un punto fijo y una columna de coordenadas.

    Cada func lleva `type_=Float` porque las columnas son NUMERIC: sin eso
    SQLAlchemy propaga NUMERIC a los literales y Postgres termina resolviendo
    la aritmética a fuerza de casts implícitos.
    """
    lat_col_rad = func.radians(lat_col.cast(Float), type_=Float)
    lon_col_rad = func.radians(lon_col.cast(Float), type_=Float)
    lat_rad = radians(lat)
    lon_rad = radians(lon)

    a = func.power(
        func.sin((lat_col_rad - lat_rad) / 2.0, type_=Float), 2, type_=Float
    ) + cos(lat_rad) * func.cos(lat_col_rad, type_=Float) * func.power(
        func.sin((lon_col_rad - lon_rad) / 2.0, type_=Float), 2, type_=Float
    )

    return 2 * _RADIO_TIERRA_KM * func.asin(func.sqrt(a, type_=Float), type_=Float)


def dentro_del_radio(
    lat_col,
    lon_col,
    *,
    lat: float,
    lon: float,
    radio,
    cota_km: float,
) -> ColumnElement[bool]:
    """Única definición de "está dentro del radio" en todo el servicio.

    `radio` admite una columna además de un número, porque en el sentido
    proveedor -> pedidos cada pedido trae el suyo. `cota_km` es el techo con
    el que se recorta el bounding box, que sí necesita un valor fijo para
    poder apoyarse en el índice.
    """
    min_lat, max_lat, min_lon, max_lon = _bounding_box(lat, lon, cota_km)
    return and_(
        lat_col.between(min_lat, max_lat),
        lon_col.between(min_lon, max_lon),
        _haversine_km(lat_col, lon_col, lat, lon) <= radio,
    )


def _locales_que_reciben(db: Session, *columnas):
    """Locales que hoy pueden recibir un pedido, con su dirección.

    Tres apagados que el sistema ya ofrece y que hasta ahora no llegaban acá:
    el proveedor puede apagar la recepción local por local, un local puede
    estar dado de baja, y la cuenta entera puede estar en pausa o eliminada
    (`account_deletion_service` deja al usuario en INACTIVO). Sin esto el
    interruptor no significaba nada para los avisos.

    Se bloquea solo el valor explícito y no el NULL: las tres columnas son
    nulables con default encendido, así que tratar NULL como "apagado" dejaría
    mudo a un local que nunca tocó el interruptor.
    """
    return (
        db.query(*columnas)
        .select_from(Direccion)
        .join(LocalProveedor, Direccion.local_proveedor_id == LocalProveedor.id)
        .join(Proveedor, Proveedor.id == LocalProveedor.proveedor_id)
        .join(Usuario, Usuario.id == Proveedor.usuario_id)
        .filter(
            Direccion.estado == EstadoDireccionEnum.ACTIVO,
            LocalProveedor.estado.is_distinct_from(EstadoLocalEnum.INACTIVO),
            LocalProveedor.activo_recibir_solicitudes.is_distinct_from(False),
            Usuario.estado.is_distinct_from(EstadoUsuarioEnum.INACTIVO),
            Usuario.estado.is_distinct_from(
                EstadoUsuarioEnum.SUSPENDIDO_VOLUNTARIO
            ),
        )
    )


def usuarios_proveedores_en_radio(
    db: Session,
    categoria_ids: set[int] | list[int],
    lat: Decimal | float,
    lon: Decimal | float,
    radio_km: Decimal | float,
) -> list[int]:
    """IDs de usuario de los proveedores que atienden esas categorías y
    tienen al menos un local que recibe pedidos dentro del radio.

    Se usa el local más cercano: una cadena con matriz lejos y sucursal
    cerca sí puede atender el pedido.
    """
    if not categoria_ids:
        return []

    lat_f, lon_f, radio_f = float(lat), float(lon), float(radio_km)

    filas = (
        _locales_que_reciben(db, Proveedor.usuario_id)
        .join(ProveedorCategoria, ProveedorCategoria.proveedor_id == Proveedor.id)
        .filter(
            ProveedorCategoria.categoria_id.in_(list(categoria_ids)),
            dentro_del_radio(
                Direccion.latitud,
                Direccion.longitud,
                lat=lat_f,
                lon=lon_f,
                radio=radio_f,
                cota_km=radio_f,
            ),
        )
        .distinct()
        .all()
    )

    return [usuario_id for (usuario_id,) in filas]


def contar_proveedores_en_radio(
    db: Session,
    categoria_ids: set[int] | list[int],
    lat: Decimal | float,
    lon: Decimal | float,
    radio_km: Decimal | float,
) -> int:
    """Cuántos negocios alcanzarían un pedido en ese punto.

    Sirve para avisarle al cliente antes de publicar, en vez de dejar que el
    pedido expire en silencio sin haber sido visto por nadie.
    """
    return len(
        usuarios_proveedores_en_radio(db, categoria_ids, lat, lon, radio_km)
    )


def coordenadas_de_locales(db: Session, proveedor_id: int) -> list[tuple[float, float]]:
    """Puntos desde los que este proveedor puede alcanzar un pedido."""
    filas = (
        _locales_que_reciben(db, Direccion.latitud, Direccion.longitud)
        .filter(
            LocalProveedor.proveedor_id == proveedor_id,
            Direccion.latitud.isnot(None),
            Direccion.longitud.isnot(None),
        )
        .distinct()
        .all()
    )
    return [(float(lat), float(lon)) for lat, lon in filas]


def proveedor_alcanza(
    db: Session,
    proveedor_id: int,
    lat: Decimal | float,
    lon: Decimal | float,
    radio_km: Decimal | float,
) -> bool:
    """¿Algún local del proveedor cae dentro del radio de ese punto?

    Resuelto en SQL con el mismo predicado que el listado, y no con el util de
    Python, que redondea a dos decimales: con ese redondeo los dos caminos
    discrepan en el borde y un pedido podría no mostrarse pero sí aceptar
    oferta.
    """
    lat_f, lon_f, radio_f = float(lat), float(lon), float(radio_km)

    return db.query(
        _locales_que_reciben(db, Direccion.id)
        .filter(
            LocalProveedor.proveedor_id == proveedor_id,
            dentro_del_radio(
                Direccion.latitud,
                Direccion.longitud,
                lat=lat_f,
                lon=lon_f,
                radio=radio_f,
                cota_km=radio_f,
            ),
        )
        .exists()
    ).scalar()


def filtro_solicitudes_alcanzables(
    db: Session, proveedor_id: int, estado=None
) -> ColumnElement[bool]:
    """Predicado para el listado del proveedor: el pedido entra si cae dentro
    de SU propio radio respecto de alguno de los locales del proveedor.

    Sin ningún local ubicable el predicado es falso: sin ubicación no hay
    forma de establecer cercanía, y dejarlo pasar convertiría "no cargar la
    ubicación del local" en una exención del radio.

    `estado` debe ser el mismo que filtra la consulta que va a usar este
    predicado: acota el techo del bounding box a los pedidos que esa consulta
    puede llegar a devolver.
    """
    locales = coordenadas_de_locales(db, proveedor_id)
    if not locales:
        return false()

    # El bounding box necesita un techo fijo, pero cada pedido trae su propio
    # radio y el job de descubrimiento lo amplía. Se consulta el máximo real
    # en vez de derivarlo de los parámetros, que un admin puede cambiar sin
    # que este código se entere.
    #
    # Acotado al mismo estado que la consulta: el schema admite radios de
    # hasta 500 km, así que un solo pedido excepcional -- incluso uno cerrado
    # hace meses -- estiraría la caja a escala de país y dejaría el índice sin
    # efecto para todos los listados.
    consulta_maximo = db.query(func.max(Solicitud.radio_busqueda_km))
    if estado is not None:
        consulta_maximo = consulta_maximo.filter(Solicitud.estado == estado)
    maximo = consulta_maximo.scalar()
    cota_km = (
        float(maximo)
        if maximo is not None
        else float(get_valor(db, "radio_busqueda_km", "8"))
    )

    return or_(
        *[
            dentro_del_radio(
                Solicitud.latitud,
                Solicitud.longitud,
                lat=lat,
                lon=lon,
                radio=Solicitud.radio_busqueda_km,
                cota_km=cota_km,
            )
            for lat, lon in locales
        ]
    )
