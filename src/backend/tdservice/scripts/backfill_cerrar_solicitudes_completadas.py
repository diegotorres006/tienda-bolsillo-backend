"""
Cierra retroactivamente las solicitudes cuya oferta adjudicada ya llegó a un
estado terminal (COMPLETADA o CANCELADA).

Antes de este cambio, `RequestService._OFERTA_A_SOLICITUD_ESTADO` no tenía
entradas para esos dos casos, así que una Solicitud se quedaba pegada en
ACEPTADA para siempre incluso después de que la entrega se completara o una
disputa la cancelara -- el filtro "Completados" de Mis Pedidos (que consulta
`estado == CERRADO`) nunca encontraba nada. El fix ya cubre las
transiciones nuevas (ver `_OFERTA_A_SOLICITUD_ESTADO`); este script arregla
las solicitudes que quedaron mal desde antes de ese fix.

Es idempotente: una solicitud que ya está CERRADA/CANCELADA no vuelve a
tocarse (el `estado == ACEPTADA` del filtro la excluye directamente).

No hay un framework de migraciones (Alembic) en este proyecto -- por eso
esto es un script aparte y no una migración versionada. Se ejecuta a mano,
una sola vez por ambiente, apuntando a variables de entorno reales de esa
base de datos (no las de desarrollo local).

Uso:
    cd src/backend/tdservice
    PYTHONPATH=src .venv/bin/python scripts/backfill_cerrar_solicitudes_completadas.py [--dry-run]
"""

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.enums import EstadoOfertaEnum, EstadoSolicitudEnum
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Solicitud import Solicitud

# La oferta que decide el destino de la solicitud es la más reciente entre
# las que llegaron a un estado terminal -- una solicitud pudo tener más de
# una adjudicación a lo largo de su vida (ej. la primera se liberó y volvió
# a ACTIVO, otra más tarde sí se completó).
_ESTADO_TERMINAL_A_SOLICITUD = {
    EstadoOfertaEnum.COMPLETADA: EstadoSolicitudEnum.CERRADO,
    EstadoOfertaEnum.CANCELADA: EstadoSolicitudEnum.CANCELADA,
}


def main(dry_run: bool) -> None:
    db = SessionLocal()
    try:
        solicitudes = (
            db.query(Solicitud)
            .filter(Solicitud.estado == EstadoSolicitudEnum.ACEPTADA)
            .all()
        )
        cambios = 0
        for solicitud in solicitudes:
            oferta_terminal = (
                db.query(Oferta)
                .filter(
                    Oferta.solicitud_id == solicitud.id,
                    Oferta.estado.in_(_ESTADO_TERMINAL_A_SOLICITUD.keys()),
                )
                .order_by(Oferta.updated_at.desc())
                .first()
            )
            if oferta_terminal is None:
                continue

            nuevo_estado = _ESTADO_TERMINAL_A_SOLICITUD[oferta_terminal.estado]
            print(
                f"#{solicitud.id}: {solicitud.estado.value} -> {nuevo_estado.value} "
                f"(oferta #{oferta_terminal.id} en {oferta_terminal.estado.value})"
            )
            cambios += 1
            if not dry_run:
                solicitud.estado = nuevo_estado

        if dry_run:
            print(
                f"\n[dry-run] {cambios} solicitudes cambiarían de "
                f"{len(solicitudes)} en ACEPTADA. Nada se guardó."
            )
        else:
            db.commit()
            print(
                f"\n{cambios} solicitudes actualizadas de "
                f"{len(solicitudes)} que estaban en ACEPTADA."
            )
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
