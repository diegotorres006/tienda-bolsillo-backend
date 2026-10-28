from datetime import datetime, timedelta

from fastapi import BackgroundTasks, status
from sqlalchemy.orm import Session

from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.models.Calificacion import Calificacion
from tdservice.app.models.CalificacionApp import CalificacionApp
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.enums import (
    EstadoEntregaEnum,
    EstadoTransaccionEnum,
    RolUsuarioEnum,
)
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.calificacion_app_repository import (
    create_calificacion as create_calificacion_app,
)
from tdservice.app.repository.calificacion_app_repository import (
    get_calificacion_by_usuario_and_transaccion,
)
from tdservice.app.repository.calificacion_repository import (
    count_calificaciones_by_evaluador,
    get_calificacion_by_evaluador_and_transaccion,
    get_promedio_by_evaluado,
    revelar_calificaciones_de_transaccion,
    revelar_calificaciones_vencidas,
)
from tdservice.app.repository.calificacion_repository import (
    create_calificacion as create_calificacion_usuario,
)
from tdservice.app.repository.cliente_repository import get_cliente_by_id
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.repository.proveedor_repository import (
    get_proveedor_by_id,
    get_proveedor_by_usuario_id,
)
from tdservice.app.repository.transaccion_repository import (
    get_by_id as get_transaccion_by_id,
)
from tdservice.app.schemas.request.calificacion import (
    CalificacionTransaccionCreateRequest,
)
from tdservice.app.schemas.response.calificacion import (
    CalificacionPromedioSchema,
    CalificacionSchema,
    CalificacionTransaccionResponse,
)
from tdservice.app.schemas.response.calificacion_app import CalificacionAppSchema
from tdservice.app.services.interfaces.calificacion_service import ICalificacionService


def _nombre_cliente(cliente: Cliente) -> str:
    partes = [
        cliente.primer_nombre,
        cliente.segundo_nombre,
        cliente.apellido_paterno,
        cliente.apellido_materno,
    ]
    nombre = " ".join(parte.strip() for parte in partes if parte and parte.strip())
    return nombre or cliente.codigo_cliente or f"Cliente #{cliente.id}"


def _nombre_proveedor(proveedor: Proveedor) -> str:
    partes = [
        proveedor.primer_nombre_representante,
        proveedor.segundo_nombre_representante,
        proveedor.apellido_paterno_representante,
        proveedor.apellido_materno_representante,
    ]
    representante = " ".join(
        parte.strip() for parte in partes if parte and parte.strip()
    )
    return (
        proveedor.nombre_comercial
        or proveedor.razon_social
        or representante
        or proveedor.codigo_proveedor
        or f"Proveedor #{proveedor.id}"
    )


class CalificacionService(ICalificacionService):
    """Orquesta el flujo de calificación post-transacción."""

    # Cada cuántas calificaciones a la contraparte se le pide al usuario,
    # de forma esporádica, que también califique la app (ver
    # debe_calificar_app en CalificacionTransaccionResponse).
    _CALIFICACIONES_APP_CADA = 5
    _VENTANA_REVELACION_DEFECTO_DIAS = 7

    def _contraparte_ya_califico(
        self, db: Session, transaccion_id: int, evaluador_id: int
    ) -> bool:
        return (
            db.query(Calificacion)
            .filter(
                Calificacion.transaccion_id == transaccion_id,
                Calificacion.evaluador_id != evaluador_id,
            )
            .first()
            is not None
        )

    def revelar_por_transaccion(self, db: Session, transaccion_id: int) -> int:
        """Publica ambas calificaciones de una transacción y recién ahí avisa
        de las notas bajas.

        El aviso de nota baja va acá y no al crear la calificación: avisarle
        al proveedor apenas lo califican le decía qué nota recibió antes de
        que él calificara, que es exactamente el canal de represalia que el
        doble ciego viene a cerrar.
        """
        reveladas = revelar_calificaciones_de_transaccion(db, transaccion_id)
        if reveladas:
            db.commit()
            self._notificar_notas_bajas(db, transaccion_id)
        return reveladas

    def revelar_vencidas(self, db: Session) -> int:
        """Publica las que esperaron demasiado a una contraparte que nunca
        calificó."""
        dias = int(
            get_valor(
                db,
                "calificacion_ventana_revelacion_dias",
                self._VENTANA_REVELACION_DEFECTO_DIAS,
            )
        )
        pendientes = (
            db.query(Calificacion.transaccion_id)
            .filter(
                Calificacion.revelada.is_(False),
                Calificacion.created_at
                <= datetime.now() - timedelta(days=dias),
            )
            .distinct()
            .all()
        )
        reveladas = revelar_calificaciones_vencidas(db, dias)
        for (transaccion_id,) in pendientes:
            if transaccion_id is not None:
                self._notificar_notas_bajas(db, transaccion_id)
        return reveladas

    def _notificar_notas_bajas(self, db: Session, transaccion_id: int) -> None:
        """Avisa al proveedor de una nota baja ya revelada, para que pueda
        reaccionar en vez de que el comentario quede enterrado.

        Sin evento de tiempo real a propósito: esto va solo a la campana y no
        cambia ninguna lista ni badge, así que el push es el canal correcto.
        """
        bajas = (
            db.query(Calificacion)
            .filter(
                Calificacion.transaccion_id == transaccion_id,
                Calificacion.revelada.is_(True),
                Calificacion.puntuacion <= 3,
            )
            .all()
        )
        for calificacion in bajas:
            proveedor = get_proveedor_by_usuario_id(db, calificacion.evaluado_id)
            if proveedor is None:
                continue
            event_bus.publish(NotificationDispatchEvent(
                method="_task_low_rating_to_provider",
                args=(
                    calificacion.evaluado_id,
                    transaccion_id,
                    calificacion.puntuacion,
                    calificacion.comentario,
                ),
                needs_background_tasks=False,
            ))

    def get_mi_promedio(self, db: Session, usuario_id: int) -> CalificacionPromedioSchema:
        """Promedio y total de calificaciones recibidas por el usuario."""
        promedio, total = get_promedio_by_evaluado(db, usuario_id)
        return CalificacionPromedioSchema(promedio=round(promedio, 1), total=total)

    def ya_califico_transaccion(
        self, db: Session, transaccion_id: int, usuario_id: int
    ) -> bool:
        """Indica si el usuario ya calificó la transacción."""
        transaccion = get_transaccion_by_id(db, transaccion_id)
        if not transaccion:
            return False
        cliente = get_cliente_by_id(db, transaccion.cliente_id)
        proveedor = get_proveedor_by_id(db, transaccion.proveedor_id)
        if not cliente or not proveedor:
            return False
        if cliente.usuario_id != usuario_id and proveedor.usuario_id != usuario_id:
            return False
        return bool(
            get_calificacion_by_evaluador_and_transaccion(
                db, usuario_id, transaccion_id
            )
            or get_calificacion_by_usuario_and_transaccion(
                db, usuario_id, transaccion_id
            )
        )

    def create_transaccion_calificacion(
        self,
        db: Session,
        data: CalificacionTransaccionCreateRequest,
        current_user: Usuario,
        background_tasks: BackgroundTasks | None = None,
    ) -> CalificacionTransaccionResponse:
        transaccion = get_transaccion_by_id(db, data.transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        if transaccion.estado != EstadoTransaccionEnum.VERIFICADO:
            raise BussinesException(
                detail="Solo se pueden calificar transacciones verificadas",
                status_code=status.HTTP_409_CONFLICT,
            )
        if (
            not transaccion.entrega
            or transaccion.entrega.estado_entrega != EstadoEntregaEnum.COMPLETADA
        ):
            raise BussinesException(
                detail="Solo se pueden calificar entregas completadas",
                status_code=status.HTTP_409_CONFLICT,
            )

        cliente = get_cliente_by_id(db, transaccion.cliente_id)
        proveedor = get_proveedor_by_id(db, transaccion.proveedor_id)
        if not cliente or not proveedor:
            raise BussinesException(
                detail="La transacción no tiene perfiles válidos de cliente/proveedor",
                status_code=status.HTTP_409_CONFLICT,
            )

        evaluador_id = current_user.id
        if cliente.usuario_id == current_user.id:
            evaluado_id = proveedor.usuario_id
            evaluado_tipo = RolUsuarioEnum.PROVEEDOR
            evaluado_nombre = _nombre_proveedor(proveedor)
        elif proveedor.usuario_id == current_user.id:
            evaluado_id = cliente.usuario_id
            evaluado_tipo = RolUsuarioEnum.CLIENTE_FINAL
            evaluado_nombre = _nombre_cliente(cliente)
        else:
            raise BussinesException(
                detail="No autorizado para calificar esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )

        if evaluador_id == evaluado_id:
            raise BussinesException(
                detail="No puedes calificarte a ti mismo",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        if get_calificacion_by_evaluador_and_transaccion(
            db, evaluador_id, data.transaccion_id
        ) or get_calificacion_by_usuario_and_transaccion(
            db, evaluador_id, data.transaccion_id
        ):
            raise BussinesException(
                detail="Ya registraste una calificación para esta transacción",
                status_code=status.HTTP_409_CONFLICT,
            )

        calificacion_app = None
        if data.app is not None:
            calificacion_app = CalificacionApp(
                usuario_id=evaluador_id,
                transaccion_id=data.transaccion_id,
                puntuacion=data.app.puntuacion,
                comentario=data.app.comentario,
                tags=data.app.tags,
                aspecto_evaluado=data.app.aspecto_evaluado,
            )
        calificacion_usuario = Calificacion(
            evaluador_id=evaluador_id,
            evaluado_id=evaluado_id,
            transaccion_id=data.transaccion_id,
            puntuacion=data.contraparte.puntuacion,
            comentario=data.contraparte.comentario,
            tags=data.contraparte.tags,
        )

        try:
            if calificacion_app is not None:
                create_calificacion_app(db, calificacion_app, commit=False)
            create_calificacion_usuario(db, calificacion_usuario, commit=False)
            db.commit()
            if calificacion_app is not None:
                db.refresh(calificacion_app)
            db.refresh(calificacion_usuario)
        except Exception as exc:
            db.rollback()
            raise BussinesException(
                detail=f"Error inesperado al registrar la calificación: {exc!s}",
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            ) from exc

        # Si la contraparte ya había calificado, ninguna de las dos pudo
        # influir en la otra: se revelan juntas. Si no, esta queda oculta
        # hasta que el otro califique o venza el plazo.
        revelada = self._contraparte_ya_califico(
            db, data.transaccion_id, evaluador_id
        )
        if revelada:
            self.revelar_por_transaccion(db, data.transaccion_id)

        total_calificaciones = count_calificaciones_by_evaluador(db, evaluador_id)
        debe_calificar_app = (
            total_calificaciones % self._CALIFICACIONES_APP_CADA == 0
        )

        return CalificacionTransaccionResponse(
            transaccion_id=data.transaccion_id,
            evaluado_nombre=evaluado_nombre,
            evaluado_tipo=evaluado_tipo,
            app=CalificacionAppSchema.model_validate(calificacion_app)
            if calificacion_app is not None
            else None,
            contraparte=CalificacionSchema.model_validate(calificacion_usuario),
            debe_calificar_app=debe_calificar_app,
            revelada=revelada,
        )


def get_calificacion_service() -> ICalificacionService:
    return CalificacionService()
