from abc import ABC, abstractmethod

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.response.nota_interna import NotaInternaSchema


class INotaInternaService(ABC):
    @abstractmethod
    def listar_notas(
        self, db: Session, solicitud_id: int, proveedor_id: int
    ) -> list[NotaInternaSchema]: ...

    @abstractmethod
    def crear_nota(
        self,
        db: Session,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        current_user: Usuario,
        mensaje: str,
    ) -> NotaInternaSchema: ...
