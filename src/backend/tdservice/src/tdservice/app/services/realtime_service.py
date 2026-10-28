"""
realtime_service.py — Canal de eventos de dominio servidor→cliente.

Reutiliza el WebSocket por usuario que el chat ya mantiene abierto en "modo
ligero": es el único socket que la app sostiene mientras está en foreground,
así que los eventos del ciclo del pedido viajan por ahí en vez de abrir una
segunda conexión.

Los tipos de evento nuevos son retrocompatibles a propósito: una app vieja
que no los conozca los ignora, y así no hace falta subir
WEBSOCKET_PROTOCOL_VERSION (subirla cerraría con código 4004 la conexión de
toda app ya publicada).
"""

import logging

from sqlalchemy.orm import Session

from tdservice.app.models.Oferta import Oferta

logger = logging.getLogger(__name__)

TIPO_EVENTO_PEDIDO = "pedido_actualizado"
TIPO_EVENTO_NOTIFICACION = "notificacion_nueva"


class RealtimeService:

    def usuarios_de_oferta(self, db: Session, oferta: Oferta) -> list[int]:
        """IDs de usuario del cliente dueño de la solicitud y del proveedor
        dueño de la oferta — los dos lados que deben ver el cambio."""
        from tdservice.app.repository.cliente_repository import get_cliente_by_id
        from tdservice.app.repository.proveedor_repository import get_proveedor_by_id

        usuarios: list[int] = []

        solicitud = oferta.solicitud
        if solicitud is not None:
            cliente = get_cliente_by_id(db, solicitud.cliente_id)
            if cliente is not None:
                usuarios.append(cliente.usuario_id)

        proveedor = get_proveedor_by_id(db, oferta.proveedor_id)
        if proveedor is not None:
            usuarios.append(proveedor.usuario_id)

        return usuarios

    def usuarios_proveedores_por_categorias(
        self, db: Session, categoria_ids: set[int] | list[int]
    ) -> list[int]:
        """Proveedores cuyas categorías hacen match con una solicitud.

        Se resuelven los destinatarios reales en vez de empujar el evento a
        todos los conectados: un pedido nuevo solo le cambia la pantalla a
        quien puede ofertarlo.
        """
        from tdservice.app.models.Categoria import ProveedorCategoria
        from tdservice.app.models.Proveedor import Proveedor

        if not categoria_ids:
            return []

        filas = (
            db.query(Proveedor.usuario_id)
            .join(ProveedorCategoria, ProveedorCategoria.proveedor_id == Proveedor.id)
            .filter(ProveedorCategoria.categoria_id.in_(list(categoria_ids)))
            .distinct()
            .all()
        )
        return [usuario_id for (usuario_id,) in filas]

    def usuarios_de_ids(
        self, db: Session, cliente_id: int | None, proveedor_id: int | None
    ) -> list[int]:
        """Variante para cuando el caller ya perdió la entidad — por ejemplo un
        job que liberó la reserva y quiere avisar después de hacer commit."""
        from tdservice.app.repository.cliente_repository import get_cliente_by_id
        from tdservice.app.repository.proveedor_repository import get_proveedor_by_id

        usuarios: list[int] = []

        if cliente_id is not None:
            cliente = get_cliente_by_id(db, cliente_id)
            if cliente is not None:
                usuarios.append(cliente.usuario_id)

        if proveedor_id is not None:
            proveedor = get_proveedor_by_id(db, proveedor_id)
            if proveedor is not None:
                usuarios.append(proveedor.usuario_id)

        return usuarios

    def usuarios_de_transaccion(self, db: Session, transaccion) -> list[int]:
        """IDs de usuario de los dos lados de una transacción."""
        from tdservice.app.repository.cliente_repository import get_cliente_by_id
        from tdservice.app.repository.proveedor_repository import get_proveedor_by_id

        usuarios: list[int] = []

        cliente = get_cliente_by_id(db, transaccion.cliente_id)
        if cliente is not None:
            usuarios.append(cliente.usuario_id)

        proveedor = get_proveedor_by_id(db, transaccion.proveedor_id)
        if proveedor is not None:
            usuarios.append(proveedor.usuario_id)

        return usuarios

    def pedido_actualizado(
        self,
        usuario_ids: list[int],
        evento: str,
        *,
        solicitud_id: int | None = None,
        oferta_id: int | None = None,
        estado_oferta: str | None = None,
    ) -> None:
        """Empuja un cambio de estado del pedido a los usuarios conectados.

        No falla nunca hacia el caller: el WS es el camino rápido, no la
        fuente de verdad — quien no esté conectado reconcilia al reanudar.
        """
        from tdservice.app.services.chat_service import _schedule_notify, manager

        payload = {
            "type": TIPO_EVENTO_PEDIDO,
            "evento": evento,
            "solicitud_id": solicitud_id,
            "oferta_id": oferta_id,
            "estado_oferta": estado_oferta,
        }

        for usuario_id in usuario_ids:
            try:
                _schedule_notify(manager.send_to_user(usuario_id, payload))
            except Exception:
                logger.warning(
                    "realtime: no se pudo empujar '%s' al usuario %s",
                    evento,
                    usuario_id,
                    exc_info=True,
                )

    def notificacion_nueva(self, usuario_id: int, notif_type: str) -> None:
        """Avisa que ya hay una notificación guardada para este usuario.

        Evento propio y no `pedido_actualizado` a propósito: se emite después
        del commit, así que cuando la app consulta el contador la fila ya
        existe. Colgarlo del evento de pedidos habría dejado la campana
        corriendo contra un guardado que todavía no había ocurrido.
        """
        from tdservice.app.services.chat_service import _schedule_notify, manager

        payload = {"type": TIPO_EVENTO_NOTIFICACION, "notif_type": notif_type}
        try:
            _schedule_notify(manager.send_to_user(usuario_id, payload))
        except Exception:
            logger.warning(
                "realtime: no se pudo avisar de la notificación al usuario %s",
                usuario_id,
                exc_info=True,
            )
