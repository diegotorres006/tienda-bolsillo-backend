import base64
import logging
import os
import re
import smtplib
import ssl
from email.mime.image import MIMEImage
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
from functools import lru_cache
from pathlib import Path

import requests

from tdservice.app.core.email_config import email_config
from tdservice.app.core.exceptions import SMTPEmailError
from tdservice.app.services.interfaces.email_service import IEmailService
from tdservice.app.utils.verification import get_verification_expiration_hours

logger = logging.getLogger(__name__)

# Logo de marca embebido inline (cid) en vez de referenciado por URL: así el
# correo no depende de que un host externo (antes imgur) siga sirviendo la
# imagen, y funciona igual sin importar si el backend expone o no una URL
# pública de assets estáticos.
_LOGO_CID = "logo_tienda_bolsillo.png"
_LOGO_PATH = Path(__file__).resolve().parent.parent / "assets" / "icono_email.png"


@lru_cache(maxsize=1)
def _logo_bytes() -> bytes:
    return _LOGO_PATH.read_bytes()


class DurableEmailError(Exception):
    def __init__(self, outcome, reason=None):
        self.outcome = outcome
        self.reason = reason
        super().__init__(outcome)


class EmailService(IEmailService):
    """
    Servicio para el envío de correos electrónicos mediante SMTP2GO.
    
    Este servicio gestiona:
    - Envío de emails de reseteo de contraseña
    - Construcción de URLs de reset con tokens
    - Integración con SMTP2GO API
    - Manejo de errores de envío
    """

    def __init__(self):
        """
        Inicializa el servicio de email con las credenciales del proveedor
        desde la configuración global.
        """
        self.api_key = email_config.smtp_email_api_key
        self.api_url = email_config.smtp_email_api_url
        self.from_email = email_config.smtp_email_from
        self.from_name = email_config.smtp_email_from_name
        self.template_id = email_config.smtp_email_template_id
        self.app_base_url = email_config.app_base_url
        self.api_public_base_url = email_config.api_public_base_url
        self.reset_endpoint = email_config.reset_password_endpoint
        self.verification_expiration_hours = get_verification_expiration_hours()

    def _require_str(self, value: str | None, field_name: str) -> str:
        """Garantiza que un valor de configuración esté presente y sea string."""
        if not value:
            if getattr(self, "durable_delivery", False):
                raise DurableEmailError("failed", "missing_configuration")
            raise SMTPEmailError(
                f"Falta la configuración obligatoria: {field_name}. Verifica variables de entorno o config.json."
            )
        return value

    def _smtp2go_logo_inline(self) -> dict:
        """
        Entrada para el array `inlines` de la API de SMTP2GO: el logo se
        referencia en el HTML como `cid:{_LOGO_CID}` y SMTP2GO usa el
        `filename` como identificador de esa referencia.
        """
        return {
            "filename": _LOGO_CID,
            "mimetype": "image/png",
            "fileblob": base64.b64encode(_logo_bytes()).decode("ascii"),
        }

    def send_reset_password_email(
        self, email: str, code: str, user_name: str | None = None
    ) -> bool:
        """
        Envía un correo electrónico de reseteo de contraseña al usuario con el código de validación.

        Args:
            email (str): Dirección de correo electrónico del destinatario.
            code (str): Código de validación de 6 dígitos para resetear la contraseña.
            user_name (str | None): Nombre del usuario para personalizar el correo.
            
        Returns:
            bool: True si el email se envió exitosamente.
            
        Raises:
            SMTPEmailError: Si ocurre un error al enviar el correo electrónico.
            
        Ejemplo:
            >>> service = EmailService()
            >>> service.send_reset_password_email(
            ...     email="user@example.com",
            ...     code="123456",
            ...     user_name="Juan"
            ... )
            True
        """
        try:
            reset_url = self._build_reset_password_url()
            
            subject = "Restablecer contraseña - Tienda Bolsillo"
            html_body = self._build_email_body(reset_url, user_name, code)
            text_body = self._build_text_body(reset_url, user_name, code)

            provider = (email_config.email_provider or "smtp2go").lower()
            if provider == "gmail_smtp":
                return self._send_gmail_smtp(
                    to_email=email,
                    subject=subject,
                    html_body=html_body,
                    text_body=text_body,
                    inline_logo=True,
                )
            else:
                if not self.api_key or not re.match(r"^api-[A-Za-z0-9]{32}$", self.api_key):
                    raise SMTPEmailError(
                        "API Key inválida o no configurada. Debe tener el formato 'api-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' de SMTP2GO."
                    )
                sender_email = self._require_str(self.from_email, "SMTP_EMAIL_FROM")
                sender_name = self._require_str(self.from_name, "SMTP_EMAIL_FROM_NAME")
                payload = {
                    "api_key": self.api_key,
                    "to": [email],
                    "sender": f"{sender_name} <{sender_email}>",
                    "subject": subject,
                    "html_body": html_body,
                    "text_body": text_body,
                    "inlines": [self._smtp2go_logo_inline()],
                }
                return self._send_email_request(payload)

        except Exception as e:
            raise SMTPEmailError("No se pudo enviar el correo de recuperación.") from None

    def send_verification_email(
        self, email: str, code: str, user_name: str | None = None,
        *, expires_in_minutes: int | None = None,
    ) -> bool:
        """
        Envía un correo electrónico de verificación de email al usuario con el código de validación.

        Args:
            email (str): Dirección de correo electrónico del destinatario.
            code (str): Código de validación de 6 dígitos para verificar el email.
            user_name (str | None): Nombre del usuario para personalizar el correo.
            
        Returns:
            bool: True si el email se envió exitosamente.
            
        Raises:
            SMTPEmailError: Si ocurre un error al enviar el correo electrónico.
        """
        logger.info("Solicitando envío de correo de verificación")
        try:
            business = expires_in_minutes is not None
            subject = "tienda bolsillo | Verifica tu correo" if business else "Tienda Bolsillo VERIFICA TU CUENTA"
            if business:
                unit = "minuto" if expires_in_minutes == 1 else "minutos"
                expiration = f"{expires_in_minutes} {unit}"
            else:
                expiration = f"{self.verification_expiration_hours} horas"
            html_body = self._build_verification_email_body(user_name, code, expiration, business=business)
            text_body = self._build_verification_text_body(user_name, code, expiration, business=business)

            provider = (email_config.email_provider or "smtp2go").lower()
            if provider == "gmail_smtp":
                return self._send_gmail_smtp(
                    to_email=email,
                    subject=subject,
                    html_body=html_body,
                    text_body=text_body,
                    inline_logo=True,
                )
            else:
                if not self.api_key or not re.match(r"^api-[A-Za-z0-9]{32}$", self.api_key):
                    if business:
                        raise DurableEmailError("failed", "missing_configuration")
                    raise SMTPEmailError(
                        "API Key inválida o no configurada. Debe tener el formato 'api-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' de SMTP2GO."
                    )
                if business and not all((self.api_url, self.from_email, self.from_name)):
                    raise DurableEmailError("failed", "missing_configuration")
                sender_email = self._require_str(self.from_email, "SMTP_EMAIL_FROM")
                sender_name = self._require_str(self.from_name, "SMTP_EMAIL_FROM_NAME")
                payload = {
                    "to": [email],
                    "sender": f"{sender_name} <{sender_email}>",
                    "subject": subject,
                    "html_body": html_body,
                    "text_body": text_body,
                    "inlines": [self._smtp2go_logo_inline()],
                }
                if business:
                    return self._send_durable_request(payload)
                return self._send_email_request({"api_key": self.api_key, **payload})

        except DurableEmailError:
            raise
        except Exception:
            logger.error("No se pudo enviar el correo de verificación.")
            raise SMTPEmailError("No se pudo enviar el correo de verificación.") from None

    def send_store_member_invitation_email(
        self, email: str, token: str, local_nombre: str, expiration_hours: int
    ) -> bool:
        """
        Invita a alguien a activar la cuenta delegada de un local (Fase 2 /
        HU-2a). El link lleva un token de activación, no un código -- lo abre
        quien va a operar el local, no el dueño que invitó.
        """
        logger.info("Solicitando envío de invitación de sucursal")
        try:
            subject = f"Te invitaron a operar {local_nombre} en Tienda Bolsillo"
            html_body = self._build_store_invitation_email_body(
                token, local_nombre, expiration_hours
            )
            text_body = self._build_store_invitation_text_body(
                token, local_nombre, expiration_hours
            )

            provider = (email_config.email_provider or "smtp2go").lower()
            if provider == "gmail_smtp":
                return self._send_gmail_smtp(
                    to_email=email,
                    subject=subject,
                    html_body=html_body,
                    text_body=text_body,
                    inline_logo=True,
                )
            else:
                if not self.api_key or not re.match(r"^api-[A-Za-z0-9]{32}$", self.api_key):
                    raise SMTPEmailError(
                        "API Key inválida o no configurada. Debe tener el formato 'api-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' de SMTP2GO."
                    )
                sender_email = self._require_str(self.from_email, "SMTP_EMAIL_FROM")
                sender_name = self._require_str(self.from_name, "SMTP_EMAIL_FROM_NAME")
                payload = {
                    "api_key": self.api_key,
                    "to": [email],
                    "sender": f"{sender_name} <{sender_email}>",
                    "subject": subject,
                    "html_body": html_body,
                    "text_body": text_body,
                    "inlines": [self._smtp2go_logo_inline()],
                }
                return self._send_email_request(payload)

        except Exception as e:
            logger.error("No se pudo enviar la invitación de sucursal.")
            raise SMTPEmailError("No se pudo enviar la invitación de sucursal.") from None

    def _build_store_invitation_email_body(
        self, token: str, local_nombre: str, expiration_hours: int
    ) -> str:
        deep_link = f"tiendabolsillo://activar-sucursal?token={token}"

        return f"""
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <title>Invitación a Tienda Bolsillo</title>
        </head>
        <body style="font-family: Arial, sans-serif; color: #333; text-align: center; padding: 20px;">
            <div style="max-width: 600px; margin: 0 auto; text-align: left;">
                <div style="text-align: center; margin-bottom: 10px;">
                    <h2 style="font-weight: bold; margin: 0;">Tienda Bolsillo</h2>
                </div>
                <div style="text-align: center; margin-bottom: 20px;">
                    <img src="cid:{_LOGO_CID}" alt="Tienda Bolsillo Logo" style="width: 150px; height: auto;">
                </div>

                <h1 style="text-align: center; font-size: 24px; margin-bottom: 20px;">Te invitaron a operar {local_nombre}</h1>

                <p>Vas a poder iniciar sesión con tu propio correo y contraseña para atender los pedidos de <strong>{local_nombre}</strong>.</p>

                <div style="text-align: center; margin: 20px 0;">
                    <a href="{deep_link}"
                       style="display:inline-block;background-color:#3498db;color:#ffffff;
                              text-decoration:none;padding:12px 28px;border-radius:6px;font-weight:bold;">
                        Activar cuenta y crear contraseña
                    </a>
                </div>

                <p>Por seguridad, este enlace expira en <strong>{expiration_hours} horas</strong>.</p>

                <hr style="border: none; border-top: 1px solid #ccc; margin: 20px 0;">

                <p>Si no esperabas esta invitación, puedes ignorar este correo.</p>

                <p style="font-size: 12px; color: #555; text-align: center; margin-top: 30px;">
                    © 2026 Tienda Bolsillo. Todos los derechos reservados.
                </p>
            </div>
        </body>
        </html>
        """

    def _build_store_invitation_text_body(
        self, token: str, local_nombre: str, expiration_hours: int
    ) -> str:
        return f"""
Te invitaron a operar {local_nombre}

Vas a poder iniciar sesión con tu propio correo y contraseña para atender
los pedidos de {local_nombre}.

Abre este link en tu celular para activar la cuenta y crear tu contraseña:
tiendabolsillo://activar-sucursal?token={token}

Este enlace expira en {expiration_hours} horas.

Si no esperabas esta invitación, puedes ignorar este correo.
        """

    def _build_reset_password_url(self) -> str:
        """
        Construye la URL completa para el reseteo de contraseña.
        
        Args:
            token (str): Token JWT de reseteo.
            
        Returns:
            str: URL completa a la vista de reseteo (sin token en la URL).
            
        Ejemplo:
            >>> service._build_reset_password_url("abc123")
            'https://tuapp.com/reset-password?token=abc123'
        """
        base_url = self._require_str(self.app_base_url, "APP_BASE_URL").rstrip('/')
        endpoint = self._require_str(self.reset_endpoint, "RESET_PASSWORD_ENDPOINT").lstrip('/')
        return f"{base_url}/{endpoint}"

    def _build_email_body(self, reset_url: str, user_name: str | None, code: str) -> str:
        """
        Construye el cuerpo HTML del email de reseteo.
        
        Args:
            reset_url (str): URL completa para resetear la contraseña.
            user_name (str | None): Nombre del usuario.
            code (str): Código de 6 dígitos para reseteo.
            
        Returns:
            str: HTML del email.
        """
        greeting = f"Hola {user_name}," if user_name else "Hola,"

        return f"""
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <title>Restablecer contraseña</title>
        </head>
        <body style="font-family: Arial, sans-serif; color: #333; text-align: center; padding: 20px;">
            <div style="max-width: 600px; margin: 0 auto; text-align: left;">
                <div style="text-align: center; margin-bottom: 10px;">
                    <h2 style="font-weight: bold; margin: 0;">Tienda Bolsillo</h2>
                </div>
                <div style="text-align: center; margin-bottom: 20px;">
                    <img src="cid:{_LOGO_CID}" alt="Tienda Bolsillo Logo" style="width: 150px; height: auto;">
                </div>

                <h1 style="text-align: center; font-size: 24px; margin-bottom: 20px;">Restablecer contraseña</h1>

                <p>{greeting}</p>
                
                <p>Recibimos una solicitud para restablecer la contraseña de tu cuenta. Si fuiste tú, por favor ingresa el siguiente código en la app móvil para crear una nueva contraseña:</p>
                
                <div style="background-color: #f8f9fa; padding: 15px; margin: 20px 0; border: 2px solid #3498db; text-align: center; border-radius: 5px;">
                    <p style="margin: 0; font-size: 28px; font-family: monospace; letter-spacing: 3px; font-weight: bold; color: #333;">{code}</p>
                </div>
                
                <p>Por tu seguridad, este código expirará en <strong>60 minutos</strong>.</p>
                
                <p>Si no solicitaste este cambio, puedes ignorar este correo.</p>
                
                <hr style="border: none; border-top: 1px solid #ccc; margin: 20px 0;">
                
                <p style="font-size: 12px; color: #555;">
                    Si necesitas ayuda, contacta a nuestro equipo de soporte.
                </p>
                
                <p style="font-size: 12px; color: #555; text-align: center; margin-top: 30px;">
                    © 2026 Tienda Bolsillo. Todos los derechos reservados.
                </p>
            </div>
        </body>
        </html>
        """

    def _build_text_body(self, reset_url: str, user_name: str | None, code: str) -> str:
        """
        Construye el cuerpo de texto plano del email (fallback).
        
        Args:
            reset_url (str): URL completa para resetear la contraseña.
            user_name (str | None): Nombre del usuario.
            code (str): Código de 6 dígitos para reseteo.
            
        Returns:
            str: Texto plano del email.
        """
        greeting = f"Hola {user_name}," if user_name else "Hola,"
        
        return f"""
Tienda Bolsillo
Restablecer contraseña

{greeting}

Recibimos una solicitud para restablecer la contraseña de tu cuenta. Si fuiste tú, por favor ingresa el siguiente código para crear una nueva contraseña:

{code}

Por tu seguridad, este código expirará en 60 minutos.

Si no solicitaste este cambio, puedes ignorar este correo.

---
Si necesitas ayuda, contacta a nuestro equipo de soporte.

© 2026 Tienda Bolsillo. Todos los derechos reservados.
        """

    def _build_verification_email_body(
        self, user_name: str | None, code: str, expiration: str, *, business: bool,
    ) -> str:
        """
        Construye el cuerpo HTML del email de verificación.
        
        Args:
            user_name (str | None): Nombre del usuario.
            code (str): Código de verificación.
            expiration (str): Plazo que se mostrará al usuario.
        """
        greeting = f"Hola {user_name}," if user_name else "Hola,"
        location = "el formulario de Mi Negocio" if business else "la aplicación"
        brand = "tienda bolsillo" if business else "Tienda Bolsillo"
        mobile_link = "" if business else f"""
                <div style="text-align: center; margin: 20px 0;">
                    <a href="{self.api_public_base_url}/verify?code={code}"
                       style="display:inline-block;background-color:#3498db;color:#ffffff;
                              text-decoration:none;padding:12px 28px;border-radius:6px;font-weight:bold;">
                        Abrir la app y autocompletar
                    </a>
                </div>
                <p style="font-size: 12px; color: #777; text-align: center;">
                    ¿No funciona el botón? Ingresa el código de arriba manualmente en la app.
                </p>
        """

        return f"""
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <title>{'Verifica tu correo' if business else 'Verifica tu cuenta'}</title>
        </head>
        <body style="font-family: Arial, sans-serif; color: #333; text-align: center; padding: 20px;">
            <div style="max-width: 600px; margin: 0 auto; text-align: left;">
                <div style="text-align: center; margin-bottom: 10px;">
                    <h2 style="font-weight: bold; margin: 0;">{brand}</h2>
                </div>
                <div style="text-align: center; margin-bottom: 20px;">
                    <img src="cid:{_LOGO_CID}" alt="Logo de {brand}" style="width: 150px; height: auto;">
                </div>

                <h1 style="text-align: center; font-size: 24px; margin-bottom: 20px;">¡Ya falta poco!</h1>

                <p>{greeting}</p>
                <p>¡Gracias por registrarte en {brand}!</p>
                
                <p>Para completar tu registro, por favor ingresa el siguiente código de verificación en {location}:</p>
                
                <div style="background-color: #f8f9fa; padding: 15px; margin: 20px 0; border: 2px solid #3498db; text-align: center; border-radius: 5px;">
                    <p style="margin: 0; font-size: 28px; font-family: monospace; letter-spacing: 3px; font-weight: bold; color: #333;">{code}</p>
                </div>

                <p>Por tu seguridad, este código expirará en <strong>{expiration}</strong>.</p>

                {mobile_link}

                <hr style="border: none; border-top: 1px solid #ccc; margin: 20px 0;">

                <p style="text-align: center;">Bienvenido/a, a la experiencia de comercio digital en venta social.</p>

                <hr style="border: none; border-top: 1px solid #ccc; margin: 20px 0;">

                <p>Si no solicitaste este registro, puedes ignorar el correo.</p>
                
                <p><strong>Confidencialidad y Cumplimiento Legal:</strong></p>
                <p style="font-size: 12px; color: #555;">
                    La información contenida en este mensaje es confidencial y para uso exclusivo de su destinatario. Se prohíbe su distribución o copia total o parcial sin autorización previa de www.tiendabolsillo.com Este mensaje cumple con la Ley de Comercio Electrónico, Firmas Electrónicas y Mensajes de Datos, y su Reglamento vigente en Ecuador. Las opiniones expresadas que no correspondan al modelo de negocio son responsabilidad exclusiva del remitente.
                </p>
                
                <p style="font-size: 12px; color: #555; text-align: center; margin-top: 30px;">
                    © 2026 {brand}. Todos los derechos reservados.
                </p>
            </div>
        </body>
        </html>
        """

    def _build_verification_text_body(
        self, user_name: str | None, code: str, expiration: str, *, business: bool,
    ) -> str:
        """
        Construye el cuerpo de texto plano del email de verificación (fallback).
        
        Args:
            user_name (str | None): Nombre del usuario.
            code (str): Código de 6 dígitos para verificación.
            
        Returns:
            str: Texto plano del email.
        """
        greeting = f"Hola {user_name}," if user_name else "Hola,"
        location = "el formulario de Mi Negocio" if business else "la aplicación"
        brand = "tienda bolsillo" if business else "Tienda Bolsillo"
        mobile_link = "" if business else (
            "Si estás en tu celular, abre este enlace para autocompletar el código en la app: "
            f"{self.api_public_base_url}/verify?code={code}\n\n"
        )

        return f"""
¡Ya falta poco!

{greeting}

¡Gracias por registrarte en {brand}!

Para completar tu registro, por favor ingresa el siguiente código de verificación en {location}:

{code}

Por tu seguridad, este código expirará en {expiration}.

{mobile_link}---
Bienvenido/a, a la experiencia de comercio digital en venta social.
---

Si no solicitaste este registro, puedes ignorar el correo.

Confidencialidad y Cumplimiento Legal:
La información contenida en este mensaje es confidencial y para uso exclusivo de su destinatario. Se prohíbe su distribución o copia total o parcial sin autorización previa de www.tiendabolsillo.com Este mensaje cumple con la Ley de Comercio Electrónico, Firmas Electrónicas y Mensajes de Datos, y su Reglamento vigente en Ecuador. Las opiniones expresadas que no correspondan al modelo de negocio son responsabilidad exclusiva del remitente.

© 2026 {brand}. Todos los derechos reservados.
        """

    def _send_email_request(self, payload: dict) -> bool:
        """
        Envía la solicitud HTTP POST a la API de SMTP2GO con reintentos automáticos.
        
        Args:
            payload (dict): Datos del email a enviar.
            
        Returns:
            bool: True si el envío fue exitoso.
            
        Raises:
            SMTPEmailError: Si la API retorna un error o falla todos los reintentos.
        """
        import time
        
        api_url = self._require_str(self.api_url, "SMTP_EMAIL_API_URL")
        api_key = self._require_str(self.api_key, "SMTP_EMAIL_API_KEY")
        
        if getattr(self, "durable_delivery", False):
            return self._send_durable_request(payload)

        max_retries = 3
        timeout_seconds = 30  # Aumentado de 10 a 30 segundos
        
        for attempt in range(1, max_retries + 1):
            try:
                logger.info(f"Intento {attempt}/{max_retries} de enviar email a SMTP2GO (timeout={timeout_seconds}s)")
                
                response = requests.post(
                    api_url,
                    json=payload,
                    headers={
                        "Content-Type": "application/json",
                        "Accept": "application/json",
                        "X-Smtp2go-Api-Key": api_key,
                    },
                    timeout=timeout_seconds
                )
                
                if response.status_code == 200:
                    try:
                        response_data = response.json()
                    except ValueError:
                        raise SMTPEmailError("Respuesta no válida del proveedor de correo.") from None

                    # SMTP2GO responde con data.succeeded > 0 cuando hay éxito
                    succeeded = response_data.get("data", {}).get("succeeded", 0)
                    if succeeded and succeeded > 0:
                        logger.info(f"✅ SMTP2GO aceptó el envío en intento {attempt}")
                        return True
                    else:
                        error_msg = response_data.get("data", {}).get("errors") or response_data
                        logger.error(f"❌ SMTP2GO rechazó el envío en intento {attempt}")
                        raise SMTPEmailError("SMTP2GO rechazó el envío de correo.")
                else:
                    logger.error(f"❌ Error HTTP {response.status_code} en intento {attempt}", extra={"status_code": response.status_code})
                    
                    if response.status_code >= 500 and attempt < max_retries:
                        wait_time = 2 ** (attempt - 1)  # Backoff exponencial: 1s, 2s, 4s
                        logger.warning(f"Esperando {wait_time}s antes del reintento {attempt + 1}...")
                        time.sleep(wait_time)
                        continue
                    
                    raise SMTPEmailError(f"El proveedor de correo respondió HTTP {response.status_code}.")
                    
            except requests.exceptions.Timeout as e:
                logger.warning("Tiempo de espera agotado en intento %s/%s",attempt,max_retries)
                if attempt < max_retries:
                    wait_time = 2 ** (attempt - 1)
                    logger.warning(f"Esperando {wait_time}s antes del reintento {attempt + 1}...")
                    time.sleep(wait_time)
                    continue
                else:
                    raise SMTPEmailError(f"Timeout al conectar con SMTP2GO después de {max_retries} intentos")
                    
            except requests.exceptions.ConnectionError as e:
                logger.warning("Error de conexión en intento %s/%s",attempt,max_retries)
                if attempt < max_retries:
                    wait_time = 2 ** (attempt - 1)
                    logger.warning(f"Esperando {wait_time}s antes del reintento {attempt + 1}...")
                    time.sleep(wait_time)
                    continue
                else:
                    raise SMTPEmailError(f"Error de conexión con SMTP2GO después de {max_retries} intentos")

    def _send_durable_request(self, payload):
        try:
            response = requests.post(self.api_url, json=payload, headers={
                "Content-Type": "application/json", "Accept": "application/json",
                "X-Smtp2go-Api-Key": self.api_key,
            }, timeout=30)
        except requests.exceptions.ConnectTimeout:
            raise DurableEmailError("safe_retry", "connect_timeout") from None
        except requests.exceptions.RequestException:
            raise DurableEmailError("uncertain", "response_unknown") from None
        if response.status_code == 429:
            raise DurableEmailError("safe_retry", "rate_limited")
        if response.status_code >= 500:
            raise DurableEmailError("uncertain", f"provider_http_{response.status_code}")
        if response.status_code != 200:
            raise DurableEmailError("failed", f"provider_http_{response.status_code}")
        try:
            data = response.json().get("data", {})
        except (ValueError, AttributeError):
            raise DurableEmailError("uncertain", "invalid_response") from None
        if data.get("succeeded", 0) > 0:
            self.last_provider_id = str(data.get("email_id") or "")[:200] or None
            return True
        raise DurableEmailError("failed", "provider_rejected")

    def _send_gmail_smtp(
        self,
        to_email: str,
        subject: str,
        html_body: str,
        text_body: str,
        inline_logo: bool = False,
    ) -> bool:
        """
        Envía correo usando SMTP de Gmail con STARTTLS (requiere App Password y 2FA).
        Usa `email_config.smtp_username` y `email_config.smtp_password`.
        """
        server_host = email_config.smtp_server or "smtp.gmail.com"
        server_port = int(email_config.smtp_port or 587)
        username = os.getenv("SMTP_USERNAME") or email_config.smtp_username or self.from_email
        password = email_config.smtp_password or os.getenv("SMTP_PASSWORD")
        from_email = self._require_str(self.from_email, "SMTP_EMAIL_FROM")
        from_name = self._require_str(self.from_name, "SMTP_EMAIL_FROM_NAME")
        username = self._require_str(username, "SMTP_USERNAME")

        # Normalizar posibles espacios en contraseñas de App Password de Gmail
        if isinstance(password, str):
            password = password.replace(" ", "")

        if not password:
            raise SMTPEmailError(
                "Falta la contraseña SMTP (App Password). Configúrala en la variable de entorno SMTP_PASSWORD o en config." 
            )

        # "related" envuelve a "alternative" solo cuando hay logo inline: así
        # el cliente de correo sabe que la imagen adjunta es parte del cuerpo
        # (referenciada vía cid:) y no un adjunto suelto.
        msg = MIMEMultipart("related") if inline_logo else MIMEMultipart("alternative")
        msg["Subject"] = subject
        msg["From"] = f"{from_name} <{from_email}>"
        msg["To"] = to_email

        alternative = MIMEMultipart("alternative") if inline_logo else msg
        alternative.attach(MIMEText(text_body, "plain", "utf-8"))
        alternative.attach(MIMEText(html_body, "html", "utf-8"))

        if inline_logo:
            msg.attach(alternative)
            logo = MIMEImage(_logo_bytes(), _subtype="png")
            logo.add_header("Content-ID", f"<{_LOGO_CID}>")
            logo.add_header("Content-Disposition", "inline", filename=_LOGO_CID)
            msg.attach(logo)

        context = ssl.create_default_context()
        try:
            with smtplib.SMTP(server_host, server_port, timeout=15) as server:
                server.ehlo()
                server.starttls(context=context)
                server.ehlo()
                server.login(username, password)
                server.sendmail(from_email, [to_email], msg.as_string())
            logger.info("Gmail SMTP aceptó el envío")
            return True
        except smtplib.SMTPAuthenticationError:
            raise SMTPEmailError("Autenticación SMTP fallida: verifica App Password y 2FA en Gmail")
        except smtplib.SMTPException as e:
            raise SMTPEmailError("No se pudo completar el envío por SMTP.") from None
        except requests.exceptions.RequestException as e:
            raise SMTPEmailError("No se pudo completar la solicitud al proveedor de correo.") from None


    def send_plain_email(
        self,
        to_email: str,
        subject: str,
        text_body: str,
        html_body: str | None = None,
        *,
        inline_logo: bool = False,
    ) -> bool:
        """Envía un correo simple a través del proveedor configurado (SMTP2GO o Gmail)."""
        resolved_html = html_body or f"<pre style='font-family:Arial,sans-serif;white-space:pre-wrap'>{text_body}</pre>"
        provider = (email_config.email_provider or "smtp2go").lower()
        if provider == "gmail_smtp":
            return self._send_gmail_smtp(
                to_email=to_email,
                subject=subject,
                html_body=resolved_html,
                text_body=text_body,
                inline_logo=inline_logo,
            )
        from_email = self._require_str(self.from_email, "SMTP_EMAIL_FROM")
        from_name = self._require_str(self.from_name, "SMTP_EMAIL_FROM_NAME")
        return self._send_email_request(
            {
                "sender": f"{from_name} <{from_email}>",
                "to": [to_email],
                "subject": subject,
                "html_body": resolved_html,
                "text_body": text_body,
                **({"inlines": [self._smtp2go_logo_inline()]} if inline_logo else {}),
            }
        )


def get_email_service() -> IEmailService:
    return EmailService()
