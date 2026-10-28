"""Deriva provincia/cantón/parroquia a partir de una coordenada.

Al cliente ya no se le piden: marca el punto en el mapa y la división
territorial queda determinada por esa coordenada. Guardarla igual sirve
para segmentar por territorio (expansión ciudad por ciudad, reportes)
apoyándose en el catálogo INEC que pobló la migración 069.

Todo el módulo es best-effort y corre fuera del request: si Nominatim no
responde o el nombre no cruza contra el catálogo, los campos quedan en
NULL y no se interrumpe nada.
"""

import logging
import unicodedata
from decimal import Decimal

from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.ClienteDireccion import ClienteDireccion
from tdservice.app.models.Direccion import Canton, Parroquia, Provincia
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.services.interfaces.geo_reverse_service import IGeoReverseService
from tdservice.app.utils.nominatim_client import reverse_geocode

logger = logging.getLogger(__name__)


def _normalizar(nombre: str) -> str:
    """Compara nombres sin acentos ni mayúsculas: el catálogo INEC escribe
    "Cañar" y Nominatim puede devolver "Canar" o "CAÑAR"."""
    sin_acentos = unicodedata.normalize("NFKD", nombre)
    sin_acentos = "".join(c for c in sin_acentos if not unicodedata.combining(c))
    return " ".join(sin_acentos.lower().split())


class GeoReverseService(IGeoReverseService):
    def resolver_territorio(
        self, db: Session, lat: Decimal | float, lon: Decimal | float
    ) -> tuple[int | None, int | None, int | None]:
        """Retorna (provincia_id, cantón_id, parroquia_id); cualquiera puede
        ser None si no se resolvió."""
        resultado = reverse_geocode(float(lat), float(lon))
        if resultado is None:
            return None, None, None

        nombre_provincia, nombre_canton, nombre_parroquia = resultado

        provincia = self._buscar(db, Provincia, nombre_provincia)
        if provincia is None:
            return None, None, None

        canton = self._buscar(
            db, Canton, nombre_canton, Canton.provincia_id == provincia.id
        )
        if canton is None:
            return provincia.id, None, None

        parroquia = self._buscar(
            db, Parroquia, nombre_parroquia, Parroquia.canton_id == canton.id
        )
        return provincia.id, canton.id, parroquia.id if parroquia else None

    def _buscar(self, db: Session, modelo, nombre: str | None, *filtros):
        if not nombre:
            return None
        objetivo = _normalizar(nombre)
        for fila in db.query(modelo).filter(*filtros).all():
            if _normalizar(fila.nombre) == objetivo:
                return fila
        return None

    def completar_direccion_cliente(self, direccion_id: int) -> None:
        db = SessionLocal()
        try:
            direccion = db.get(ClienteDireccion, direccion_id)
            if direccion is None or not direccion.tiene_ubicacion:
                return

            provincia_id, canton_id, parroquia_id = self.resolver_territorio(
                db, direccion.latitud, direccion.longitud
            )
            if provincia_id is None:
                return

            direccion.provincia_id = provincia_id
            direccion.canton_id = canton_id
            direccion.parroquia_id = parroquia_id
            db.commit()
        except Exception as exc:
            db.rollback()
            logger.warning(
                "completar_direccion_cliente falló para %s: %s", direccion_id, exc
            )
        finally:
            db.close()

    def completar_solicitud(self, solicitud_id: int) -> None:
        db = SessionLocal()
        try:
            solicitud = db.get(Solicitud, solicitud_id)
            if solicitud is None:
                return

            _, canton_id, _ = self.resolver_territorio(
                db, solicitud.latitud, solicitud.longitud
            )
            if canton_id is None:
                return

            solicitud.canton_id = canton_id
            db.commit()
        except Exception as exc:
            db.rollback()
            logger.warning("completar_solicitud falló para %s: %s", solicitud_id, exc)
        finally:
            db.close()


def get_geo_reverse_service() -> IGeoReverseService:
    return GeoReverseService()
