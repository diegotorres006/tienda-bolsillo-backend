"""
chat_repository.py — Acceso a datos para el sistema de chat.

Patrón: funciones puras (no clases), igual que request_repository y offer_repository.
"""

import logging
from datetime import UTC
from math import ceil

from sqlalchemy import update
from sqlalchemy.orm import Session

from tdservice.app.models.Chat import Conversacion, Mensaje
from tdservice.app.utils.pagination import paginate

logger = logging.getLogger(__name__)


# ─────────────────────────────────────────────────────────────────────────────
# Conversaciones
# ─────────────────────────────────────────────────────────────────────────────

def get_conversacion_by_id(db: Session, conversacion_id: int) -> Conversacion | None:
    return db.query(Conversacion).filter(Conversacion.id == conversacion_id).first()


def get_conversacion_by_oferta_id(
    db: Session,
    oferta_id: int,
) -> Conversacion | None:
    """Retorna la primera conversación vinculada a una oferta."""
    return (
        db.query(Conversacion)
        .filter(Conversacion.oferta_id == oferta_id)
        .first()
    )


def has_conversacion_between(db: Session, cliente_id: int, proveedor_id: int) -> bool:
    """
    True si existe al menos una conversación entre este cliente y proveedor
    (siempre nace de una oferta real, ver UniqueConstraint en Conversacion).
    Se usa como prueba de que hubo contacto comercial previo antes de
    autorizar acciones sensibles como iniciar una llamada.
    """
    return (
        db.query(Conversacion.id)
        .filter(
            Conversacion.cliente_id == cliente_id,
            Conversacion.proveedor_id == proveedor_id,
        )
        .first()
        is not None
    )


def get_conversaciones_by_solicitud_id(
    db: Session,
    solicitud_id: int,
) -> list[Conversacion]:
    """Retorna todas las conversaciones vinculadas a una solicitud."""
    from tdservice.app.models.Oferta import Oferta
    oferta_ids = [
        row[0]
        for row in db.query(Oferta.id).filter(Oferta.solicitud_id == solicitud_id).all()
    ]
    if not oferta_ids:
        return []
    return (
        db.query(Conversacion)
        .filter(Conversacion.oferta_id.in_(oferta_ids))
        .all()
    )


def get_conversacion_by_oferta(
    db: Session,
    oferta_id: int,
    cliente_id: int,
    proveedor_id: int,
) -> Conversacion | None:
    return (
        db.query(Conversacion)
        .filter(
            Conversacion.oferta_id == oferta_id,
            Conversacion.cliente_id == cliente_id,
            Conversacion.proveedor_id == proveedor_id,
        )
        .first()
    )


def create_conversacion(
    db: Session,
    oferta_id: int,
    cliente_id: int,
    proveedor_id: int,
) -> Conversacion:
    # Si la oferta ya fue aceptada, ambos lados pueden mensajear de inmediato
    from tdservice.app.models.enums import (
        ESTADOS_OFERTA_ADJUDICADA as _ESTADOS_ADJUDICADA,
    )
    from tdservice.app.models.Oferta import Oferta as _Oferta
    oferta = db.query(_Oferta).filter(_Oferta.id == oferta_id).first()
    ya_aceptada = bool(oferta and oferta.estado in _ESTADOS_ADJUDICADA)

    conv = Conversacion(
        oferta_id=oferta_id,
        cliente_id=cliente_id,
        proveedor_id=proveedor_id,
        estado="ACTIVA",
        iniciada_por_cliente=ya_aceptada,
    )
    db.add(conv)
    db.commit()
    db.refresh(conv)
    logger.info(
        "conversacion_created id=%s oferta_id=%s cliente_id=%s proveedor_id=%s",
        conv.id, oferta_id, cliente_id, proveedor_id,
    )
    return conv


def get_or_create_conversacion(
    db: Session,
    oferta_id: int,
    cliente_id: int,
    proveedor_id: int,
) -> tuple[Conversacion, bool]:
    """Retorna (conversacion, created). Idempotente."""
    conv = get_conversacion_by_oferta(db, oferta_id, cliente_id, proveedor_id)
    if conv:
        return conv, False
    conv = create_conversacion(db, oferta_id, cliente_id, proveedor_id)
    return conv, True


def get_conversaciones_by_cliente(
    db: Session,
    cliente_id: int,
    page: int = 1,
    limit: int = 20,
) -> tuple[list[Conversacion], int, int]:
    """Conversaciones del cliente, ordenadas por la fecha del último mensaje (actualización)."""
    q = (
        db.query(Conversacion)
        .filter(Conversacion.cliente_id == cliente_id)
        .order_by(Conversacion.updated_at.desc())
    )
    items, total = paginate(q, page, limit)
    total_pages = ceil(total / limit) if total > 0 else 0
    return items, total, total_pages


def get_conversaciones_by_proveedor(
    db: Session,
    proveedor_id: int,
    page: int = 1,
    limit: int = 20,
) -> tuple[list[Conversacion], int, int]:
    """Conversaciones del proveedor, ordenadas por la fecha de actualización."""
    q = (
        db.query(Conversacion)
        .filter(Conversacion.proveedor_id == proveedor_id)
        .order_by(Conversacion.updated_at.desc())
    )
    items, total = paginate(q, page, limit)
    total_pages = ceil(total / limit) if total > 0 else 0
    return items, total, total_pages


def bloquear_conversaciones_por_solicitud(
    db: Session,
    solicitud_id: int,
    oferta_aceptada_id: int | None = None,
) -> int:
    """
    Bloquea todas las conversaciones vinculadas a una solicitud,
    excepto la de la oferta aceptada (si se proporcionó).

    Retorna el número de conversaciones bloqueadas.
    """
    from tdservice.app.models.Oferta import Oferta

    subq = (
        db.query(Oferta.id)
        .filter(Oferta.solicitud_id == solicitud_id)
    )
    if oferta_aceptada_id is not None:
        subq = subq.filter(Oferta.id != oferta_aceptada_id)

    oferta_ids = [row[0] for row in subq.all()]
    if not oferta_ids:
        return 0

    count = (
        db.query(Conversacion)
        .filter(
            Conversacion.oferta_id.in_(oferta_ids),
            Conversacion.estado == "ACTIVA",
        )
        .update({"estado": "BLOQUEADA"}, synchronize_session="fetch")
    )
    db.commit()
    if count > 0:
        logger.info(
            "conversaciones_bloqueadas solicitud_id=%s count=%s oferta_excluida=%s",
            solicitud_id, count, oferta_aceptada_id,
        )
    return count


def bloquear_todas_conversaciones_solicitud(db: Session, solicitud_id: int) -> int:
    """
    Bloquea TODAS las conversaciones de una solicitud (cierre sin aceptar oferta).
    """
    return bloquear_conversaciones_por_solicitud(db, solicitud_id, oferta_aceptada_id=None)


def marcar_conversacion_iniciada(db: Session, conversacion: Conversacion) -> Conversacion:
    conversacion.iniciada_por_cliente = True
    db.add(conversacion)
    db.commit()
    db.refresh(conversacion)
    return conversacion


def marcar_chat_aceptado(
    db: Session,
    oferta_aceptada_id: int,
    cliente_id: int,
    proveedor_id: int,
) -> None:
    """
    Al aceptar una oferta, garantiza que la conversación exista y está habilitada
    para ambos lados (iniciada_por_cliente=True). Crea la conversación si no existe.
    """
    conv, created = get_or_create_conversacion(db, oferta_aceptada_id, cliente_id, proveedor_id)
    if not conv.iniciada_por_cliente:
        conv.iniciada_por_cliente = True
        db.add(conv)
        db.commit()
        logger.info(
            "chat_aceptado_desbloqueado oferta_id=%s conv_id=%s created=%s",
            oferta_aceptada_id, conv.id, created,
        )


def bloquear_chats_post_aceptacion_expirados(
    db: Session,
    dias: int = 3,
    minutos_override: int | None = None,
) -> int:
    """
    Bloquea conversaciones ACTIVAS cuya oferta asociada fue aceptada hace más del
    umbral configurado. Si `minutos_override` está definido, tiene precedencia sobre `dias`
    (útil para entornos de testing con ventanas de tiempo cortas).
    """
    from datetime import datetime, timedelta

    from tdservice.app.models.Oferta import Oferta

    # fecha_aceptacion es naive UTC — datetime.utcnow() está deprecado desde
    # Python 3.12, este es el equivalente naive-UTC recomendado (PEP 615).
    ahora_utc = datetime.now(UTC).replace(tzinfo=None)
    if minutos_override is not None:
        limite = ahora_utc - timedelta(minutes=minutos_override)
    else:
        limite = ahora_utc - timedelta(days=dias)
    oferta_ids = [
        row[0] for row in db.query(Oferta.id).filter(
            Oferta.fecha_aceptacion.is_not(None),
            Oferta.fecha_aceptacion <= limite,
        ).all()
    ]
    if not oferta_ids:
        return 0

    count = (
        db.query(Conversacion)
        .filter(
            Conversacion.oferta_id.in_(oferta_ids),
            Conversacion.estado == "ACTIVA",
        )
        .update({"estado": "BLOQUEADA"}, synchronize_session="fetch")
    )
    db.commit()
    if count:
        logger.info(
            "chats_post_aceptacion_expirados_bloqueados count=%s dias=%s",
            count, dias,
        )
    return count


def touch_conversacion(db: Session, conversacion_id: int) -> None:
    """Actualiza updated_at para que el orden por 'último mensaje' funcione."""
    from sqlalchemy import func as sqlfunc
    db.execute(
        update(Conversacion)
        .where(Conversacion.id == conversacion_id)
        .values(updated_at=sqlfunc.now())
    )
    db.commit()


# ─────────────────────────────────────────────────────────────────────────────
# Mensajes
# ─────────────────────────────────────────────────────────────────────────────

def create_mensaje(
    db: Session,
    conversacion_id: int,
    remitente_tipo: str,
    remitente_id: int,
    contenido: str | None,
    tipo_contenido: str = "TEXT",
    imagen: bytes | None = None,
    imagen_mime: str | None = None,
) -> Mensaje:
    msg = Mensaje(
        conversacion_id=conversacion_id,
        remitente_tipo=remitente_tipo,
        remitente_id=remitente_id,
        contenido=contenido,
        tipo_contenido=tipo_contenido,
        imagen=imagen,
        imagen_mime=imagen_mime,
    )
    db.add(msg)
    db.commit()
    db.refresh(msg)
    return msg


def get_mensaje_by_id(db: Session, mensaje_id: int) -> Mensaje | None:
    return db.query(Mensaje).filter(Mensaje.id == mensaje_id).first()


def get_mensajes_paginados(
    db: Session,
    conversacion_id: int,
    page: int = 1,
    limit: int = 50,
) -> tuple[list[Mensaje], int, int]:
    """Mensajes de la conversación, más recientes al final (asc). Pagina desde el más antiguo."""
    q = (
        db.query(Mensaje)
        .filter(Mensaje.conversacion_id == conversacion_id)
        .order_by(Mensaje.enviado_at.asc())
    )
    # Para paginación tipo "cargar más": última página tiene los mensajes más recientes
    items, total = paginate(q, page, limit)
    total_pages = ceil(total / limit) if total > 0 else 0
    return items, total, total_pages


def marcar_mensajes_leidos(
    db: Session,
    conversacion_id: int,
    lector_tipo: str,  # CLIENTE o PROVEEDOR — marca los mensajes del OTRO lado
) -> int:
    """
    Marca como leídos todos los mensajes NO enviados por lector_tipo.
    Retorna el número de mensajes actualizados.
    """
    from datetime import datetime

    otro_tipo = "PROVEEDOR" if lector_tipo == "CLIENTE" else "CLIENTE"
    count = (
        db.query(Mensaje)
        .filter(
            Mensaje.conversacion_id == conversacion_id,
            Mensaje.remitente_tipo == otro_tipo,
            Mensaje.leido_at.is_(None),
        )
        .update({"leido_at": datetime.now(UTC)}, synchronize_session="fetch")
    )
    db.commit()
    return count


def count_mensajes_no_leidos(
    db: Session,
    conversacion_id: int,
    destinatario_tipo: str,  # CLIENTE o PROVEEDOR
) -> int:
    """Cuenta mensajes no leídos PARA destinatario_tipo (= mensajes del otro)."""
    otro_tipo = "PROVEEDOR" if destinatario_tipo == "CLIENTE" else "CLIENTE"
    return (
        db.query(Mensaje)
        .filter(
            Mensaje.conversacion_id == conversacion_id,
            Mensaje.remitente_tipo == otro_tipo,
            Mensaje.leido_at.is_(None),
        )
        .count()
    )


def count_total_no_leidos_cliente(db: Session, cliente_id: int) -> int:
    """Total de mensajes no leídos para un cliente (en todas sus conversaciones)."""
    conv_ids = [
        row[0]
        for row in db.query(Conversacion.id)
        .filter(Conversacion.cliente_id == cliente_id)
        .all()
    ]
    if not conv_ids:
        return 0
    return (
        db.query(Mensaje)
        .filter(
            Mensaje.conversacion_id.in_(conv_ids),
            Mensaje.remitente_tipo == "PROVEEDOR",
            Mensaje.leido_at.is_(None),
        )
        .count()
    )


def update_call_mensaje(db: Session, mensaje_id: int, contenido: dict) -> None:
    """
    Actualiza el contenido de un mensaje tipo CALL con el resultado de la llamada.
    contenido esperado: {"estado": "completada", "duracion_s": 120}
                      | {"estado": "sin_contestar"}
                      | {"estado": "rechazada"}
    """
    import json as _json
    db.execute(
        update(Mensaje)
        .where(Mensaje.id == mensaje_id)
        .values(contenido=_json.dumps(contenido, ensure_ascii=False))
    )
    db.commit()


def count_total_no_leidos_proveedor(db: Session, proveedor_id: int) -> int:
    """Total de mensajes no leídos para un proveedor (en todas sus conversaciones)."""
    conv_ids = [
        row[0]
        for row in db.query(Conversacion.id)
        .filter(Conversacion.proveedor_id == proveedor_id)
        .all()
    ]
    if not conv_ids:
        return 0
    return (
        db.query(Mensaje)
        .filter(
            Mensaje.conversacion_id.in_(conv_ids),
            Mensaje.remitente_tipo == "CLIENTE",
            Mensaje.leido_at.is_(None),
        )
        .count()
    )
