import logging
import os
from html import escape
from typing import Literal
from urllib.parse import urlsplit

from tdservice.app.services.email_service import EmailService, _LOGO_CID

logger = logging.getLogger(__name__)

BusinessEmailEvent = Literal[
    "account_created", "request_received", "corrections_received", "observed",
    "rejected", "approved", "update_approved", "payment_pending", "payment_confirmed",
    "renewal_10_days", "renewal_7_days", "renewal_5_days", "renewal_3_days", "renewal_1_day", "delivery_confirmed",
    "trial_10_days", "trial_7_days", "trial_3_days", "trial_1_day",
]

_MESSAGES: dict[BusinessEmailEvent, tuple[str, str, str, str]] = {
    "account_created": (
        "Tu cuenta de Mi Negocio fue creada",
        "Verificamos tu correo y creamos tu cuenta. Para acceder a Mi Negocio, "
        "abre la aplicación e inicia sesión con los datos que registraste.",
        "Ir a la aplicación", "web/descargar-app",
    ),
    "request_received": (
        "Recibimos tu solicitud de Mi Negocio",
        "Tu solicitud está pendiente de revisión. El equipo revisará los datos y documentos "
        "que enviaste. Recibirás una respuesta entre 24 y 72 horas en días laborables. "
        "Te avisaremos por correo cuando haya una decisión o se necesiten cambios.",
        "Consultar estado", "solicitud",
    ),
    "corrections_received": (
        "Recibimos tus correcciones de Mi Negocio",
        "Guardamos las correcciones y la solicitud volvió a revisión. "
        "Puedes seguir su avance en Estado. Te avisaremos por correo cuando haya una decisión.",
        "Consultar estado", "solicitud",
    ),
    "observed": (
        "Tu solicitud de Mi Negocio requiere correcciones",
        "Revisa los puntos indicados abajo. En Estado puedes actualizar los campos "
        "observados y volver a enviar la solicitud. Los datos aprobados se conservan.",
        "Revisar observaciones", "solicitud",
    ),
    "rejected": (
        "Tu solicitud de Mi Negocio fue rechazada",
        "Tu cuenta sigue disponible. Revisa el motivo y usa la opción Corregir y reenviar "
        "en Estado cuando tengas los datos o documentos actualizados.",
        "Ver motivo y corregir", "solicitud",
    ),
    "approved": (
        "Tu documentación de Mi Negocio fue aprobada",
        "La revisión de tus documentos terminó. Ya puedes consultar los planes y "
        "seleccionar el que quieras contratar para continuar con tu suscripción.",
        "Ver planes y precios", "suscripciones",
    ),
    "payment_pending": (
        "Tu pago está en revisión",
        "Recibimos el aviso de pago de tu plan PREMIUM. El equipo contable revisará "
        "el comprobante y confirmará si el dinero se acreditó. Los tiempos de las "
        "transferencias pueden variar según el banco, los fines de semana y los feriados. "
        "Te enviaremos el resultado por este correo.",
        "Consultar estado del pago", "suscripciones",
    ),
    "payment_confirmed": (
        "Confirmamos tu pago y la activación de Mi Negocio",
        "Tu pago fue confirmado y tu plan está activo. Abre la sección de descarga "
        "para instalar la app de tienda bolsillo. Después inicia sesión con el correo "
        "y la contraseña que registraste. Puedes consultar tu plan y su vigencia en "
        "la sección Suscripciones. Si necesitas ayuda, escribe a marketing@tiendabolsillo.com.",
        "Ir a la aplicación", "web/descargar-app",
    ),
    "renewal_10_days": (
        "Aviso preventivo de renovación de tu plan",
        "Tu plan de Mi Negocio vence en 10 días. Consulta la fecha y las opciones "
        "disponibles para renovarlo antes del vencimiento y continuar ofertando.",
        "Revisar y renovar plan", "suscripciones",
    ),
    "renewal_5_days": (
        "Aviso urgente de renovación de tu plan",
        "Tu plan de Mi Negocio vence en 5 días. Revisa las opciones de renovación. "
        "Cuando venza, necesitarás renovar el plan para seguir ofertando.",
        "Revisar y renovar plan", "suscripciones",
    ),
    "renewal_1_day": (
        "Aviso final de renovación de tu plan",
        "Tu plan de Mi Negocio vence en 24 horas. Al vencer podrás recibir solicitudes, "
        "pero necesitarás renovar el plan para ofertar. La participación se habilitará "
        "cuando se confirme el pago de la renovación.",
        "Revisar y renovar plan", "suscripciones",
    ),
    "delivery_confirmed": (
        "Confirmamos la recepción de tu producto",
        "Registramos tu confirmación de recepción del producto comprado en tienda bolsillo. "
        "Gracias por confirmar la entrega. Puedes consultar el pedido y sus detalles "
        "en la sección Entregas de la aplicación.",
        "Ir a la aplicación", "web/descargar-app",
    ),
    "update_approved": (
        "Tu actualización de Mi Negocio fue aprobada",
        "La revisión de tus cambios terminó. Puedes consultar los datos aprobados en Estado.",
        "Ver solicitud aprobada", "solicitud",
    ),
}

# Las plantillas explícitas conservan el texto original; el calendario se decide al encolar.
for _period in ('trial', 'renewal'):
    for _days in (10, 7, 3, 1):
        _unit = 'día' if _days==1 else 'días'
        _label = 'período de prueba' if _period=='trial' else 'plan de Mi Negocio'
        _event = f"{_period}_{_days}_{'day' if _days==1 else 'days'}"
        if _event in _MESSAGES:
            continue
        _MESSAGES[_event] = (
            f"Tu {_label} vence en {_days} {_unit}",
            f"Tu {_label} vence en {_days} {_unit}, según la fecha indicada abajo. "
            + ('Consulta los planes disponibles para continuar cuando termine tu prueba.' if _period=='trial'
               else 'Revisa las opciones para renovar antes del vencimiento.'),
            'Ver planes y suscribirme' if _period=='trial' else 'Revisar y renovar plan',
            'suscripciones',
        )

_DOCUMENT_LABELS = {
    "RUC_DOC": "Documento RUC",
    "COPIA_CEDULA": "Documento de identidad",
    "CERT_BANCARIO": "Certificado bancario",
    "FOTOS_ESTABLECIMIENTO": "Fotos del establecimiento",
    "NOMBRAMIENTO_REPRESENTANTE": "Nombramiento del representante legal",
}


def correction_email_label(label: str) -> str:
    return _DOCUMENT_LABELS.get(label, label)


def _portal_link(section: str) -> str:
    default_url = "https://tiendabolsillo.com/"
    configured = os.getenv("BUSINESS_PORTAL_URL", default_url).strip()
    try:
        parsed = urlsplit(configured)
        environment=(os.getenv("ENVIRONMENT") or os.getenv("ENV") or "").lower()
        local_http=parsed.scheme=="http" and parsed.hostname in {"localhost","127.0.0.1","::1"} and environment in {"local","test","development","dev"}
        if (parsed.scheme == "https" or local_http) and parsed.hostname and not parsed.username and not parsed.password:
            return parsed._replace(path=parsed.path.rstrip("/") + "/", query="", fragment=section).geturl()
    except ValueError:
        logger.warning("BUSINESS_PORTAL_URL inválida, se usará el portal predeterminado")
    return default_url + "#" + section


def send_business_registration_email(
    recipient: str, event: BusinessEmailEvent, request_id: int | None = None,
    *, details: tuple[tuple[str, str], ...] = (), _sender=None, _notice_reference: str | None = None,
) -> bool:
    title, message, button, section = _MESSAGES[event]
    url = _portal_link("aviso/" + _notice_reference if _notice_reference else section)
    reference = f"Solicitud n.º {request_id}" if request_id is not None else ""
    instructions = "Si el enlace te pide iniciar sesión, abre Mi Negocio desde la aplicación." if section != "web/descargar-app" else ""
    footer = "Este correo es automático. Por favor, no respondas a este mensaje."
    detail_lines = [f"{label}: {reason}" for label, reason in details]
    text_body = "\n\n".join(filter(None, (title, reference, message, "\n".join(detail_lines), f"{button}: {url}", instructions, footer)))

    reference_html = f'<p style="color:#526275;font-size:14px">{escape(reference)}</p>' if reference else ""
    details_html = "".join(
        '<div style="background-color:#f4f6f8;padding:12px 16px;margin:0 0 12px">'
        f'<strong>{escape(label)}</strong><p style="margin:6px 0 0;white-space:pre-line">{escape(reason)}</p></div>'
        for label, reason in details
    )
    instructions_html = f'<p style="font-size:14px;color:#526275">{escape(instructions)}</p>' if instructions else ""
    html_body = f"""
<div lang="es" style="background-color:#f4f6f8;padding:24px 14px;color:#18283a;font:16px/1.55 Arial,sans-serif">
  <div style="max-width:560px;margin:0 auto;background-color:#ffffff;border:1px solid #dce2e8;padding:24px">
    <div align="center" style="text-align:center"><img src="cid:{_LOGO_CID}" alt="tienda bolsillo" width="84" style="display:block;height:auto;margin:0 auto"></div>
    <h1 style="font-size:24px;line-height:1.25;margin:20px 0 10px">{escape(title)}</h1>
    {reference_html}
    <p>{escape(message)}</p>
    {details_html}
    <p align="center" style="margin:24px 0 10px;text-align:center">
      <a href="{escape(url, quote=True)}" style="display:inline-block;background-color:#a32135;color:#ffffff;padding:12px 18px;border-radius:5px;text-decoration:none;font-weight:bold">{escape(button)}</a>
    </p>
    {instructions_html}
    <p style="font-size:13px;color:#526275;border-top:1px solid #dce2e8;padding-top:14px;margin:24px 0 0">{escape(footer)}</p>
  </div>
</div>
"""
    try:
        sent = (_sender or EmailService()).send_plain_email(
            to_email=recipient,
            subject=f"tienda bolsillo | {title}",
            text_body=text_body,
            html_body=html_body,
            inline_logo=True,
        )
        if not sent:
            logger.warning("Correo de Mi Negocio no aceptado (evento=%s, solicitud=%s)", event, request_id)
        return sent
    except Exception:
        if _sender is not None:
            raise
        logger.warning("Falló el correo de Mi Negocio (evento=%s, solicitud=%s)", event, request_id)
        return False
