import enum


class NotificationTypeEnum(str, enum.Enum):
    NEW_REQUEST          = "NEW_REQUEST"
    NEW_OFFER             = "NEW_OFFER"
    OFFER_UPDATED         = "OFFER_UPDATED"
    REQUEST_UPDATED       = "REQUEST_UPDATED"
    OFFER_ACCEPTED        = "OFFER_ACCEPTED"
    TRANSACTION_VALIDATED = "TRANSACTION_VALIDATED"
    TRANSACTION_REJECTED  = "TRANSACTION_REJECTED"
    DELIVERY_CONFIRMED       = "DELIVERY_CONFIRMED"
    DELIVERY_STATUS_UPDATED  = "DELIVERY_STATUS_UPDATED"
    DELIVERY_CONFIRMATION_REMINDER_CLIENT = "DELIVERY_CONFIRMATION_REMINDER_CLIENT"
    DELIVERY_PREPARATION_REMINDER_PROVIDER = "DELIVERY_PREPARATION_REMINDER_PROVIDER"
    CHAT_MESSAGE             = "CHAT_MESSAGE"
    NEW_PAYMENT_VOUCHER      = "NEW_PAYMENT_VOUCHER"
    NEW_LOCAL_PAYMENT_ORDER  = "NEW_LOCAL_PAYMENT_ORDER"
    ORDER_CONFIRMED          = "ORDER_CONFIRMED"
    PAYMENT_SUBMITTED        = "PAYMENT_SUBMITTED"
    LOW_RATING_RECEIVED      = "LOW_RATING_RECEIVED"
    RESERVATION_EXPIRED      = "RESERVATION_EXPIRED"
    RESERVATION_EXPIRING     = "RESERVATION_EXPIRING"
    ORDER_AWAITING_PROVIDER  = "ORDER_AWAITING_PROVIDER"
    ORDER_CONFIRMED_BY_PROVIDER = "ORDER_CONFIRMED_BY_PROVIDER"
    ORDER_DECLINED_BY_PROVIDER  = "ORDER_DECLINED_BY_PROVIDER"
    DELIVERY_REGISTERED      = "DELIVERY_REGISTERED"
    DISPUTE_OPENED           = "DISPUTE_OPENED"
    ORDER_AUTO_CLOSED        = "ORDER_AUTO_CLOSED"
    DISPUTE_RESOLVED         = "DISPUTE_RESOLVED"
    REQUEST_EXPIRED          = "REQUEST_EXPIRED"
    IDENTITY_APPROVED        = "IDENTITY_APPROVED"
    IDENTITY_REJECTED        = "IDENTITY_REJECTED"
    PROVIDER_IDENTITY_APPROVED = "PROVIDER_IDENTITY_APPROVED"
    PROVIDER_IDENTITY_REJECTED = "PROVIDER_IDENTITY_REJECTED"
    PROVIDER_ACCOUNT_APPROVED  = "PROVIDER_ACCOUNT_APPROVED"
    PROVIDER_ACCOUNT_REJECTED  = "PROVIDER_ACCOUNT_REJECTED"
    OFFER_RETRACTED          = "OFFER_RETRACTED"
    OFFER_CANCELLED_ACCOUNT_CLOSED = "OFFER_CANCELLED_ACCOUNT_CLOSED"
    OFFER_WITHDRAWN_ACCOUNT_CLOSED = "OFFER_WITHDRAWN_ACCOUNT_CLOSED"
    OFFER_CANCELLED_REQUEST_CLOSED = "OFFER_CANCELLED_REQUEST_CLOSED"
    INTERNAL_NOTE_ADDED      = "INTERNAL_NOTE_ADDED"
    TRANSFER_PROPOSED        = "TRANSFER_PROPOSED"
    TRANSFER_RESOLVED        = "TRANSFER_RESOLVED"
    TRANSFER_UNATTENDED      = "TRANSFER_UNATTENDED"
    SUBSCRIPTION_PAYMENT_CONFIRMED = "SUBSCRIPTION_PAYMENT_CONFIRMED"
    SUBSCRIPTION_PAYMENT_REJECTED  = "SUBSCRIPTION_PAYMENT_REJECTED"
    SUBSCRIPTION_PAYMENT_REFUNDED  = "SUBSCRIPTION_PAYMENT_REFUNDED"
    SUBSCRIPTION_EXPIRATION_REMINDER = "SUBSCRIPTION_EXPIRATION_REMINDER"


MESSAGES = {
    NotificationTypeEnum.NEW_REQUEST: {
        "title": "Nueva solicitud: :titulo",
        "body": "Un cliente publicó: :descripcion",
        "data": {
            "type": "NEW_REQUEST",
            "solicitud_id": ":solicitud_id",
            "titulo": ":titulo",
            "screen": "RequestDetailScreen",
        },
    },
    NotificationTypeEnum.NEW_OFFER: {
        "title": "Nueva oferta de :provider_name",
        "body": ":items_count producto(s) · $:total",
        "data": {
            "type": "NEW_OFFER",
            "screen": "OfertaDetalleScreen",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.OFFER_UPDATED: {
        "title": ":provider_name actualizó su oferta",
        "body": "Revisa los nuevos precios · $:total",
        "data": {
            "type": "OFFER_UPDATED",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.REQUEST_UPDATED: {
        "title": "Solicitud actualizada",
        "body": "El cliente actualizó ':titulo'",
        "data": {
            "type": "REQUEST_UPDATED",
            "solicitud_id": ":solicitud_id",
        },
    },
    NotificationTypeEnum.OFFER_ACCEPTED: {
        "title": "¡Oferta aceptada!",
        "body": ":resumen — el cliente aceptó tu oferta",
        "data": {
            "type": "OFFER_ACCEPTED",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.TRANSACTION_VALIDATED: {
        "title": "Pago confirmado",
        "body": ":resumen — ya puedes seguir tu entrega",
        "data": {
            "type": "TRANSACTION_VALIDATED",
            "transaccion_id": ":transaccion_id",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.TRANSACTION_REJECTED: {
        "title": "Comprobante rechazado",
        "body": ":detalle",
        "data": {
            "type": "TRANSACTION_REJECTED",
            "transaccion_id": ":transaccion_id",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.DELIVERY_CONFIRMED: {
        "title": "Entrega confirmada",
        "body": ":resumen — el cliente confirmó la recepción, califica tu experiencia",
        "data": {
            "type": "DELIVERY_CONFIRMED",
            "transaccion_id": ":transaccion_id",
            "offer_id": ":offer_id",
            "screen": "CalificacionScreen",
        },
    },
    NotificationTypeEnum.DELIVERY_STATUS_UPDATED: {
        "title": "Actualización de tu pedido",
        "body": ":resumen — :estado_mensaje",
        "data": {
            "type": "DELIVERY_STATUS_UPDATED",
            "transaccion_id": ":transaccion_id",
            "offer_id": ":offer_id",
            "estado_entrega": ":estado_entrega",
        },
    },
    NotificationTypeEnum.IDENTITY_APPROVED: {
        "title": "Tu identidad fue verificada",
        "body": "Ya puedes pedir, pagar y recibir en Tienda Bolsillo",
        "data": {
            "type": "IDENTITY_APPROVED",
            "screen": "EditCustomerProfileScreen",
        },
    },
    NotificationTypeEnum.IDENTITY_REJECTED: {
        "title": "Tu verificación de identidad fue rechazada",
        "body": ":motivo",
        "data": {
            "type": "IDENTITY_REJECTED",
            "motivo": ":motivo",
            "screen": "EditCustomerProfileScreen",
        },
    },
    NotificationTypeEnum.PROVIDER_IDENTITY_APPROVED: {
        "title": "Tu negocio fue verificado",
        "body": "Ya puedes ofertar, cobrar y entregar en Tienda Bolsillo",
        "data": {
            "type": "PROVIDER_IDENTITY_APPROVED",
            "screen": "ProveedorPerfilScreen",
        },
    },
    NotificationTypeEnum.PROVIDER_IDENTITY_REJECTED: {
        "title": "La verificación de tu negocio fue rechazada",
        "body": ":motivo",
        "data": {
            "type": "PROVIDER_IDENTITY_REJECTED",
            "motivo": ":motivo",
            "screen": "VerificarIdentidadNegocioScreen",
        },
    },
    NotificationTypeEnum.PROVIDER_ACCOUNT_APPROVED: {
        "title": "Tu cuenta bancaria fue verificada",
        "body": "Ya puedes recibir pagos en tu nueva cuenta bancaria",
        "data": {
            "type": "PROVIDER_ACCOUNT_APPROVED",
            "screen": "CuentasUsuarioScreen",
        },
    },
    NotificationTypeEnum.PROVIDER_ACCOUNT_REJECTED: {
        "title": "Tu cuenta bancaria no pudo verificarse",
        "body": ":motivo",
        "data": {
            "type": "PROVIDER_ACCOUNT_REJECTED",
            "motivo": ":motivo",
            "screen": "CuentasUsuarioScreen",
        },
    },
    NotificationTypeEnum.OFFER_RETRACTED: {
        "title": "Tu oferta ya no aplica",
        "body": "El cliente movió la ubicación del pedido y tu local quedó fuera del radio de cobertura.",
        "data": {
            "type": "OFFER_RETRACTED",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.OFFER_CANCELLED_REQUEST_CLOSED: {
        "title": "Tu oferta ya no aplica",
        "body": "El pedido al que ofertaste ya no está disponible (fue cancelado o expiró).",
        "data": {
            "type": "OFFER_CANCELLED_REQUEST_CLOSED",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.OFFER_CANCELLED_ACCOUNT_CLOSED: {
        "title": "Una oferta tuya ya no aplica",
        "body": "El cliente cerró su cuenta y el pedido se canceló automáticamente.",
        "data": {
            "type": "OFFER_CANCELLED_ACCOUNT_CLOSED",
            "screen": "MisOfertasScreen",
        },
    },
    NotificationTypeEnum.OFFER_WITHDRAWN_ACCOUNT_CLOSED: {
        "title": "Una oferta de tu pedido ya no está disponible",
        "body": "El negocio cerró su cuenta y su oferta se retiró automáticamente.",
        "data": {
            "type": "OFFER_WITHDRAWN_ACCOUNT_CLOSED",
            "screen": "MisPedidosScreen",
        },
    },
    NotificationTypeEnum.INTERNAL_NOTE_ADDED: {
        "title": ":autor_nombre escribió en las notas de :solicitud_titulo",
        "body": ":mensaje_preview",
        "data": {
            "type": "INTERNAL_NOTE_ADDED",
            "solicitud_id": ":solicitud_id",
        },
    },
    NotificationTypeEnum.TRANSFER_PROPOSED: {
        "title": ":origen_local_nombre te trasladó un pedido",
        "body": ":solicitud_titulo — tienes 10 minutos para confirmarlo antes de que pase al siguiente local.",
        "data": {
            "type": "TRANSFER_PROPOSED",
            "solicitud_id": ":solicitud_id",
            "traspaso_id": ":traspaso_id",
        },
    },
    NotificationTypeEnum.TRANSFER_RESOLVED: {
        "title": ":resultado_titulo",
        "body": ":solicitud_titulo",
        "data": {
            "type": "TRANSFER_RESOLVED",
            "solicitud_id": ":solicitud_id",
            "traspaso_id": ":traspaso_id",
        },
    },
    NotificationTypeEnum.TRANSFER_UNATTENDED: {
        "title": "Pedido trasladado sin respuesta",
        "body": ":solicitud_titulo recorrió toda tu cadena de sucursales sin que nadie confirmara. Necesita atención manual.",
        "data": {
            "type": "TRANSFER_UNATTENDED",
            "solicitud_id": ":solicitud_id",
        },
    },
    NotificationTypeEnum.DELIVERY_CONFIRMATION_REMINDER_CLIENT: {
        "title": "Confirma la recepción de tu pedido",
        "body": ":resumen — ayúdanos confirmando tu recepción",
        "data": {
            "type": "DELIVERY_CONFIRMATION_REMINDER_CLIENT",
            "transaccion_id": ":transaccion_id",
            "estado_entrega": ":estado_entrega",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.DELIVERY_PREPARATION_REMINDER_PROVIDER: {
        "title": "Recordatorio de preparación y despacho",
        "body": ":resumen — sigue en :estado_entrega, prepáralo o despáchalo para evitar retrasos",
        "data": {
            "type": "DELIVERY_PREPARATION_REMINDER_PROVIDER",
            "transaccion_id": ":transaccion_id",
            "estado_entrega": ":estado_entrega",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.CHAT_MESSAGE: {
        "title": "Nuevo mensaje de :sender_name",
        "body": ":preview",
        "data": {
            "type": "CHAT_MESSAGE",
            "conversacion_id": ":conversacion_id",
            "screen": "ChatScreen",
        },
    },
    NotificationTypeEnum.NEW_PAYMENT_VOUCHER: {
        "title": "Nuevo comprobante de pago",
        "body": ":resumen — revisa y confirma el comprobante",
        "data": {
            "type": "NEW_PAYMENT_VOUCHER",
            "transaccion_id": ":transaccion_id",
            "screen": "PagosProveedorScreen",
        },
    },
    NotificationTypeEnum.NEW_LOCAL_PAYMENT_ORDER: {
        "title": "Nuevo pedido para preparar",
        "body": ":resumen — ¡prepara el pedido!",
        "data": {
            "type": "NEW_LOCAL_PAYMENT_ORDER",
            "transaccion_id": ":transaccion_id",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.ORDER_CONFIRMED: {
        "title": "¡Pedido confirmado!",
        "body": ":resumen — el negocio ya lo está preparando",
        "data": {
            "type": "ORDER_CONFIRMED",
            "transaccion_id": ":transaccion_id",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.PAYMENT_SUBMITTED: {
        "title": "Comprobante enviado",
        "body": "Le avisamos a :provider_name — te confirmaremos cuando lo valide",
        "data": {
            "type": "PAYMENT_SUBMITTED",
            "transaccion_id": ":transaccion_id",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
        },
    },
    NotificationTypeEnum.LOW_RATING_RECEIVED: {
        "title": "Calificación baja de :cliente_name",
        "body": ":puntuacion/5 en ':titulo' — :detalle",
        "data": {
            "type": "LOW_RATING_RECEIVED",
            "transaccion_id": ":transaccion_id",
            "puntuacion": ":puntuacion",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.REQUEST_EXPIRED: {
        "title": "Se venció tu pedido ':titulo'",
        "body": ":detalle",
        "data": {
            "type": "REQUEST_EXPIRED",
            "solicitud_id": ":solicitud_id",
            "screen": "SolicitudDetalleScreen",
        },
    },
    NotificationTypeEnum.DISPUTE_RESOLVED: {
        "title": "Se resolvió el reclamo",
        "body": ":detalle",
        "data": {
            "type": "DISPUTE_RESOLVED",
            "transaccion_id": ":transaccion_id",
            "offer_id": ":offer_id",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.DELIVERY_REGISTERED: {
        "title": "Tu pedido fue entregado",
        "body": ":detalle",
        "data": {
            "type": "DELIVERY_REGISTERED",
            "transaccion_id": ":transaccion_id",
            "offer_id": ":offer_id",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.DISPUTE_OPENED: {
        "title": "Un cliente reportó un problema",
        "body": "Revisa el reclamo de su entrega y respóndele.",
        "data": {
            "type": "DISPUTE_OPENED",
            "transaccion_id": ":transaccion_id",
            "offer_id": ":offer_id",
            "screen": "EntregaDetalleScreen",
        },
    },
    NotificationTypeEnum.ORDER_AUTO_CLOSED: {
        "title": "Pedido cerrado",
        "body": "Pasó el plazo para reclamos. Cuéntanos cómo te fue.",
        "data": {
            "type": "ORDER_AUTO_CLOSED",
            "transaccion_id": ":transaccion_id",
            "offer_id": ":offer_id",
            "screen": "CalificacionScreen",
        },
    },
    NotificationTypeEnum.ORDER_AWAITING_PROVIDER: {
        "title": "Confirma si puedes atender ':titulo'",
        "body": "Un cliente te eligió. Confirma en :minutos minutos o el pedido se libera.",
        "data": {
            "type": "ORDER_AWAITING_PROVIDER",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
            "minutos": ":minutos",
            "screen": "OrdenProveedorScreen",
        },
    },
    NotificationTypeEnum.ORDER_CONFIRMED_BY_PROVIDER: {
        "title": "El negocio confirmó tu pedido",
        "body": "Ya puedes pagar ':titulo'.",
        "data": {
            "type": "ORDER_CONFIRMED_BY_PROVIDER",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
            "screen": "OfertasPendientesScreen",
        },
    },
    NotificationTypeEnum.ORDER_DECLINED_BY_PROVIDER: {
        "title": "El negocio no pudo tomar tu pedido",
        "body": "':titulo' volvió a recibir ofertas. Revisa las demás opciones.",
        "data": {
            "type": "ORDER_DECLINED_BY_PROVIDER",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
            "screen": "SolicitudDetalleScreen",
        },
    },
    NotificationTypeEnum.RESERVATION_EXPIRING: {
        "title": "Te queda poco para pagar ':titulo'",
        "body": "Si no pagas en :minutos minutos, tu pedido volverá a recibir ofertas.",
        "data": {
            "type": "RESERVATION_EXPIRING",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
            "minutos": ":minutos",
            "screen": "OfertasPendientesScreen",
        },
    },
    NotificationTypeEnum.RESERVATION_EXPIRED: {
        "title": "Se liberó tu pedido ':titulo'",
        "body": ":detalle",
        "data": {
            "type": "RESERVATION_EXPIRED",
            "solicitud_id": ":solicitud_id",
            "offer_id": ":offer_id",
            "screen": "SolicitudDetalleScreen",
        },
    },
    NotificationTypeEnum.SUBSCRIPTION_PAYMENT_CONFIRMED: {
        "title": "Pago confirmado y plan activado",
        "body": "Local :local_nombre: tu plan :plan_nombre está activo hasta el :fecha_fin.",
        "data": {
            "type": "SUBSCRIPTION_PAYMENT_CONFIRMED",
            "payment_id": ":payment_id",
            "local_id": ":local_id",
            "screen": "SubscriptionScreen",
            "target_route": "/subscription",
        },
    },
    NotificationTypeEnum.SUBSCRIPTION_PAYMENT_REJECTED: {
        "title": "Pago de suscripción rechazado",
        "body": ":detalle",
        "data": {
            "type": "SUBSCRIPTION_PAYMENT_REJECTED",
            "payment_id": ":payment_id",
            "local_id": ":local_id",
            "screen": "SubscriptionScreen",
            "target_route": "/subscription",
        },
    },
    NotificationTypeEnum.SUBSCRIPTION_PAYMENT_REFUNDED: {
        "title": "Pago de suscripción reversado",
        "body": "Se reportó un reverso para el pago del local :local_nombre. Revisa tu suscripción.",
        "data": {
            "type": "SUBSCRIPTION_PAYMENT_REFUNDED",
            "payment_id": ":payment_id",
            "local_id": ":local_id",
            "screen": "SubscriptionScreen",
            "target_route": "/subscription",
        },
    },
    NotificationTypeEnum.SUBSCRIPTION_EXPIRATION_REMINDER: {
        "title": "Vencimiento de tu suscripción",
        "body": "Local :local_nombre: :detalle",
        "data": {
            "type": "SUBSCRIPTION_EXPIRATION_REMINDER",
            "subscription_id": ":subscription_id",
            "local_id": ":local_id",
            "umbral": ":umbral",
            "screen": "SubscriptionScreen",
            "target_route": "/subscription",
        },
    },
}


def parse_message(template_key: NotificationTypeEnum, data: dict):
    template = MESSAGES[template_key]
    msg = {**template, "data": dict(template["data"])}

    for key, value in data.items():
        placeholder = f":{key}"
        val_str = str(value)

        msg["title"] = msg["title"].replace(placeholder, val_str)
        msg["body"] = msg["body"].replace(placeholder, val_str)

        if "data" in msg:
            for d_key, d_value in msg["data"].items():
                if isinstance(d_value, str):
                    msg["data"][d_key] = d_value.replace(placeholder, val_str)

    return msg
