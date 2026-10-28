"""
NotificacionService: persistencia de notificaciones en base de datos.

Reglas de uso:
  - save() puede lanzar excepciones de BD.  Siempre llamarlo dentro de try/except.
  - Si falla el guardado, NO interrumpir el flujo principal (envío FCM, etc.).
  - Para aislar errores completamente, usar save_safe() que abre su propia sesión.
"""

import logging
from math import ceil

from sqlalchemy import text
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.Notificacion import Notificacion
from tdservice.app.services.interfaces.notificacion_service import INotificacionService

logger = logging.getLogger(__name__)


class NotificacionService(INotificacionService):

    def save(
        self,
        db: Session,
        usuario_id: int,
        title: str,
        body: str,
        notif_type: str,
        data: dict | None = None,
        target_route: str | None = None,
        es_finalizada: bool = False,
    ) -> Notificacion:
        """Guarda una notificación. Puede lanzar excepciones; envolver en try/except."""
        n = Notificacion(
            usuario_id=usuario_id,
            title=title,
            body=body,
            type=notif_type,
            data=data,
            target_route=target_route,
            es_finalizada=es_finalizada,
        )
        db.add(n)
        db.commit()
        db.refresh(n)
        logger.info(
            "notification_saved id=%s usuario_id=%s type=%s",
            n.id, usuario_id, notif_type,
        )

        # Después del commit, nunca antes: la campana consulta el contador al
        # recibir esto, y si la fila no existiera todavía leería el valor viejo.
        from tdservice.app.services.realtime_service import RealtimeService

        RealtimeService().notificacion_nueva(usuario_id, notif_type)
        return n

    def save_safe(
        self,
        usuario_id: int,
        title: str,
        body: str,
        notif_type: str,
        data: dict | None = None,
        target_route: str | None = None,
        es_finalizada: bool = False,
    ) -> None:
        """
        Guarda en sesión propia. Nunca lanza excepciones.
        Usar cuando el fallo NO debe afectar la sesión del llamador.
        """
        db: Session = SessionLocal()
        try:
            self.save(
                db=db,
                usuario_id=usuario_id,
                title=title,
                body=body,
                notif_type=notif_type,
                data=data,
                target_route=target_route,
                es_finalizada=es_finalizada,
            )
        except Exception as exc:
            logger.warning(
                "notif_save_safe_failed usuario_id=%s type=%s error=%s",
                usuario_id, notif_type, exc,
            )
        finally:
            db.close()

    def marcar_finalizadas_por_oferta(self, oferta_id: int) -> None:
        """
        Marca como es_finalizada=True todas las notificaciones cuyo data->>'offer_id'
        coincida con oferta_id. Abre sesión propia (patrón save_safe) → nunca lanza.
        """
        db: Session = SessionLocal()
        try:
            db.execute(
                text(
                    "UPDATE notificaciones SET es_finalizada = TRUE "
                    "WHERE data->>'offer_id' = :oid"
                ),
                {"oid": str(oferta_id)},
            )
            db.commit()
            logger.info("marcar_finalizadas oferta_id=%s OK", oferta_id)
        except Exception as exc:
            logger.warning(
                "marcar_finalizadas_failed oferta_id=%s error=%s", oferta_id, exc
            )
        finally:
            db.close()

    def count_unread(self, db: Session, usuario_id: int) -> int:
        """Cuenta notificaciones no leídas del usuario."""
        return (
            db.query(Notificacion)
            .filter(
                Notificacion.usuario_id == usuario_id,
                Notificacion.is_read == False,
            )
            .count()
        )

    def list_for_user(
        self,
        db: Session,
        usuario_id: int,
        page: int = 1,
        limit: int = 20,
        unread_only: bool = False,
        types: list[str] | None = None,
        excluir_finalizadas: bool = False,
    ) -> tuple[list[Notificacion], int, int]:
        """Retorna (items, total, total_pages)."""
        q = db.query(Notificacion).filter(Notificacion.usuario_id == usuario_id)
        if unread_only:
            q = q.filter(Notificacion.is_read == False)
        if types:
            q = q.filter(Notificacion.type.in_(types))
        if excluir_finalizadas:
            q = q.filter(Notificacion.es_finalizada == False)
        total = q.count()
        offset = (page - 1) * limit
        items = q.order_by(Notificacion.created_at.desc()).offset(offset).limit(limit).all()
        total_pages = ceil(total / limit) if total > 0 else 0
        return items, total, total_pages

    def mark_read(self, db: Session, notificacion_id: int, usuario_id: int) -> bool:
        n = (
            db.query(Notificacion)
            .filter(
                Notificacion.id == notificacion_id,
                Notificacion.usuario_id == usuario_id,
            )
            .first()
        )
        if not n:
            return False
        n.is_read = True
        db.commit()
        return True

    def mark_all_read(self, db: Session, usuario_id: int) -> int:
        count = (
            db.query(Notificacion)
            .filter(
                Notificacion.usuario_id == usuario_id,
                Notificacion.is_read == False,
            )
            .update({"is_read": True})
        )
        db.commit()
        return count

    def delete_old(self, db: Session, dias: int = 14, segundos_test: int | None = None) -> int:
        """Elimina notificaciones antiguas. Usa `segundos_test` si está definido (para tests), si no usa `dias`."""
        if segundos_test is not None:
            result = db.execute(
                text("DELETE FROM notificaciones WHERE created_at < NOW() - INTERVAL '1 second' * :seg"),
                {"seg": segundos_test},
            )
        else:
            result = db.execute(
                text("DELETE FROM notificaciones WHERE created_at < NOW() - INTERVAL '1 day' * :dias"),
                {"dias": dias},
            )
        db.commit()
        return result.rowcount


def get_notificacion_service() -> INotificacionService:
    return NotificacionService()
