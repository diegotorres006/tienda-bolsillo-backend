from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.models.NotaInternaSolicitud import NotaInternaSolicitud
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.proveedor_repository import usuarios_de_la_red
from tdservice.app.schemas.response.nota_interna import NotaInternaSchema
from tdservice.app.services.interfaces.nota_interna_service import INotaInternaService


class NotaInternaService(INotaInternaService):
    """Notas internas ancladas a la Solicitud (Fase 3 / HU-2b): coordinación
    entre el dueño y sus sucursales, visible solo para la propia red."""

    def _autor_nombre(self, usuario: Usuario) -> str:
        if usuario.local_operado is not None:
            return usuario.local_operado.nombre_local or usuario.local_operado.codigo_local
        return "Dueño"

    def _build_schema(self, nota: NotaInternaSolicitud) -> NotaInternaSchema:
        return NotaInternaSchema(
            id=nota.id,
            solicitud_id=nota.solicitud_id,
            usuario_id=nota.usuario_id,
            local_id=nota.local_id,
            autor_nombre=self._autor_nombre(nota.usuario),
            mensaje=nota.mensaje,
            created_at=nota.created_at,
        )

    def listar_notas(
        self, db: Session, solicitud_id: int, proveedor_id: int
    ) -> list[NotaInternaSchema]:
        notas = (
            db.query(NotaInternaSolicitud)
            .filter(
                NotaInternaSolicitud.solicitud_id == solicitud_id,
                NotaInternaSolicitud.proveedor_id == proveedor_id,
            )
            .order_by(NotaInternaSolicitud.created_at.asc())
            .all()
        )
        return [self._build_schema(nota) for nota in notas]

    def crear_nota(
        self,
        db: Session,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        current_user: Usuario,
        mensaje: str,
    ) -> NotaInternaSchema:
        proveedor = current_user.proveedor_operado
        if proveedor is None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="El usuario no tiene perfil de proveedor configurado",
            )

        solicitud = db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
        if not solicitud:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Solicitud no encontrada",
            )

        nota = NotaInternaSolicitud(
            solicitud_id=solicitud_id,
            proveedor_id=proveedor.id,
            usuario_id=current_user.id,
            local_id=current_user.local_operado_id,
            mensaje=mensaje,
        )
        db.add(nota)
        db.commit()
        db.refresh(nota)

        destinatarios = [
            usuario_id
            for usuario_id in usuarios_de_la_red(db, proveedor)
            if usuario_id != current_user.id
        ]
        if destinatarios:
            event_bus.publish(NotificationDispatchEvent(
                method="internal_note_added_notify",
                args=(
                    solicitud_id,
                    destinatarios,
                    self._autor_nombre(current_user),
                    mensaje,
                ),
                background_tasks=background_tasks,
            ))

        return self._build_schema(nota)


def get_nota_interna_service() -> INotaInternaService:
    return NotaInternaService()
