"""
Recalcula el `titulo` de las solicitudes ya existentes en la base de datos.

Antes de este cambio, el frontend mandaba la(s) categoría(s) elegidas como
si fueran el título del pedido (ej. "Ferretería"), lo que confundía tanto
en las pantallas de detalle/histórico como en las notificaciones push. El
backend ahora deriva el título a partir de la descripción real que escribió
el cliente (ver `RequestService._derivar_titulo`), pero eso solo aplica a
solicitudes nuevas o editadas -- este script arregla las que ya estaban
guardadas con la categoría como título.

Es idempotente: se puede correr más de una vez sin efectos raros (vuelve a
calcular el mismo título a partir de la misma descripción).

No hay un framework de migraciones (Alembic) en este proyecto -- por eso
esto es un script aparte y no una migración versionada. Se ejecuta a mano,
una sola vez por ambiente, apuntando a variables de entorno reales de esa
base de datos (no las de desarrollo local).

Uso:
    cd src/backend/tdservice
    PYTHONPATH=src .venv/bin/python scripts/backfill_titulo_solicitudes.py [--dry-run]
"""

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.services.request_service import _derivar_titulo


def main(dry_run: bool) -> None:
    db = SessionLocal()
    try:
        solicitudes = db.query(Solicitud).all()
        cambios = 0
        for solicitud in solicitudes:
            nuevo_titulo = _derivar_titulo(solicitud.descripcion)
            if nuevo_titulo == solicitud.titulo:
                continue
            print(
                f"#{solicitud.id}: {solicitud.titulo!r} -> {nuevo_titulo!r}"
            )
            cambios += 1
            if not dry_run:
                solicitud.titulo = nuevo_titulo

        if dry_run:
            print(f"\n[dry-run] {cambios} solicitudes cambiarían de {len(solicitudes)} totales. Nada se guardó.")
        else:
            db.commit()
            print(f"\n{cambios} solicitudes actualizadas de {len(solicitudes)} totales.")
    finally:
        db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Muestra qué cambiaría sin escribir nada en la base de datos.",
    )
    args = parser.parse_args()
    main(dry_run=args.dry_run)
