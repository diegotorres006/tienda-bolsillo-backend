import json
import os
from importlib import resources

import firebase_admin
from firebase_admin import credentials, messaging


class InvalidFcmTokenError(Exception):
    """Token FCM inválido, no registrado o pertenece a otro remitente."""


class FirebaseDisabledError(RuntimeError):
    """Push delivery is explicitly disabled in a local/test environment."""


def _firebase_enabled() -> bool:
    raw = os.getenv("FIREBASE_ENABLED", "true").strip().lower()
    if raw in {"1", "true", "yes", "on"}:
        return True
    if raw not in {"0", "false", "no", "off"}:
        raise RuntimeError("FIREBASE_ENABLED debe ser un booleano válido")
    environment = (os.getenv("ENVIRONMENT") or os.getenv("ENV") or "").strip().lower()
    if environment not in {"dev", "development", "local", "test"}:
        raise RuntimeError("FIREBASE_ENABLED=false solo se permite en desarrollo o pruebas locales")
    return False


def _require_firebase_enabled() -> None:
    if not _firebase_enabled():
        raise FirebaseDisabledError("Firebase desactivado: no se enviaron notificaciones push")


def _get_env_value(env_var: str, default=None):
    value = os.getenv(env_var)
    return value if value not in (None, "") else default


def _get_firebase_creds() -> dict:
    env_vars = {
        "type": "FIREBASE_TYPE",
        "project_id": "FIREBASE_PROJECT_ID",
        "private_key_id": "FIREBASE_PRIVATE_KEY_ID",
        "private_key": "FIREBASE_PRIVATE_KEY",
        "client_email": "FIREBASE_CLIENT_EMAIL",
        "client_id": "FIREBASE_CLIENT_ID",
        "auth_uri": "FIREBASE_AUTH_URI",
        "token_uri": "FIREBASE_TOKEN_URI",
        "auth_provider_x509_cert_url": "FIREBASE_AUTH_PROVIDER_X509_CERT_URL",
        "client_x509_cert_url": "FIREBASE_CLIENT_X509_CERT_URL",
        "universe_domain": "FIREBASE_UNIVERSE_DOMAIN",
    }

    creds = {}

    for key, env_var in env_vars.items():
        value = _get_env_value(env_var)

        if key == "universe_domain" and value is None:
            value = _get_env_value("UNIVERSE_DOMAIN", "googleapis.com")

        if value is not None:
            if key == "private_key":
                value = value.replace("\\n", "\n")
            creds[key] = value

    required_keys = [
        "type",
        "project_id",
        "private_key_id",
        "private_key",
        "client_email",
        "client_id",
        "auth_uri",
        "token_uri",
        "auth_provider_x509_cert_url",
        "client_x509_cert_url",
    ]

    if all(creds.get(key) for key in required_keys):
        return creds

    mounted = _get_env_value("FIREBASE_CREDENTIALS_FILE")
    if mounted:
        try:
            with open(mounted, encoding="utf-8") as f:
                data = json.load(f)
            if not isinstance(data, dict) or not all(
                isinstance(data.get(key), str) and data[key].strip() for key in required_keys
            ):
                raise ValueError
        except (OSError, ValueError):
            raise RuntimeError(
                "FIREBASE_CREDENTIALS_FILE debe apuntar a un JSON legible con todas las credenciales."
            ) from None
        return data

    package_name = __package__.split(".")[0] if __package__ else "tdservice"

    try:
        with resources.files(package_name).joinpath("firebase.json").open(
            "r",
            encoding="utf-8",
        ) as f:
            return json.load(f)
    except (FileNotFoundError, json.JSONDecodeError):
        missing = [key for key in required_keys if not creds.get(key)]
        raise RuntimeError(
            "No se encontraron credenciales válidas de Firebase. "
            f"Faltan variables FIREBASE_* para: {', '.join(missing)}. "
            "Configure las variables de entorno o monte el archivo indicado por FIREBASE_CREDENTIALS_FILE."
        )


def init_firebase():
    if not _firebase_enabled():
        return
    if not firebase_admin._apps:
        firebase_creds = _get_firebase_creds()
        cred = credentials.Certificate(firebase_creds)
        firebase_admin.initialize_app(cred)


init_firebase()


def _stringify_data(data: dict | None) -> dict:
    if not data:
        return {}

    return {str(key): str(value) for key, value in data.items()}


def _build_web_message(
    *,
    fcm_token: str,
    title: str,
    body: str,
    data: dict | None = None,
) -> messaging.Message:
    return messaging.Message(
        token=fcm_token,
        webpush=messaging.WebpushConfig(
            headers={
                "Urgency": "high",
            },
            notification=messaging.WebpushNotification(
                title=title,
                body=body,
            ),
            data=_stringify_data(data),
        ),
    )


def _build_mobile_message(
    *,
    fcm_token: str,
    title: str,
    body: str,
    data: dict | None = None,
) -> messaging.Message:
    """Android va 100% data-only (sin bloque `notification` ni
    `AndroidConfig.notification`): ese bloque apuntaba a un canal
    ("default") que la app nunca crea, así que Android lo descartaba en
    silencio al intentar mostrarlo solo. `title`/`body` viajan en `data`
    para que el propio Flutter arme el banner con el canal correcto (mismo
    patrón que ya usa `send_call_notification` para llamadas/chat, ahora
    generalizado a todos los eventos). iOS sí mantiene `aps.alert`: ahí no
    existe el problema de canal, y es la única vía confiable para que el
    sistema muestre algo si la app está totalmente cerrada.
    """
    full_data = dict(data or {})
    full_data.setdefault("title", title)
    full_data.setdefault("body", body)
    return messaging.Message(
        token=fcm_token,
        android=messaging.AndroidConfig(
            priority="high",
        ),
        apns=messaging.APNSConfig(
            headers={
                "apns-priority": "10",
                "apns-push-type": "alert",
            },
            payload=messaging.APNSPayload(
                aps=messaging.Aps(
                    alert=messaging.ApsAlert(
                        title=title,
                        body=body,
                    ),
                    content_available=True,
                ),
            ),
        ),
        data=_stringify_data(full_data),
    )


def build_push_message(
    *,
    plataforma: str,
    fcm_token: str,
    title: str,
    body: str,
    data: dict | None = None,
) -> messaging.Message:
    """Construye el `messaging.Message` según la plataforma del dispositivo,
    sin enviarlo — para usar con `send_each_push_notifications` en batch."""
    if plataforma == "web":
        return _build_web_message(fcm_token=fcm_token, title=title, body=body, data=data)
    return _build_mobile_message(fcm_token=fcm_token, title=title, body=body, data=data)


def send_each_push_notifications(
    messages: list[messaging.Message],
) -> list["messaging.SendResponse"]:
    """Envía varios mensajes FCM en un solo batch (en vez de un `send()` por
    mensaje). Devuelve la lista de `SendResponse` en el mismo orden que
    `messages`; cada uno trae `.success`/`.exception` para manejo por-item
    (ej. detectar tokens muertos) sin que un fallo tumbe a los demás."""
    if not messages:
        return []
    _require_firebase_enabled()
    return messaging.send_each(messages).responses


def is_invalid_token_exception(exc: Exception | None) -> bool:
    """True si `exc` (de un `SendResponse.exception`) indica un token FCM
    muerto/inválido, el mismo criterio que usan las funciones `send_*`."""
    return isinstance(exc, (messaging.UnregisteredError, messaging.SenderIdMismatchError))


def send_web_push_notification(
    *,
    fcm_token: str,
    title: str,
    body: str,
    data: dict | None = None,
) -> str:
    _require_firebase_enabled()
    msg = _build_web_message(fcm_token=fcm_token, title=title, body=body, data=data)

    try:
        return messaging.send(msg)
    except (messaging.UnregisteredError, messaging.SenderIdMismatchError) as exc:
        raise InvalidFcmTokenError(str(exc)) from exc


def send_call_notification(
    *,
    fcm_token: str,
    data: dict,
) -> str:
    _require_firebase_enabled()
    msg = messaging.Message(
        token=fcm_token,
        android=messaging.AndroidConfig(
            priority="high",
        ),
        apns=messaging.APNSConfig(
            headers={
                "apns-priority": "5",
                "apns-push-type": "background",
            },
            payload=messaging.APNSPayload(
                aps=messaging.Aps(
                    content_available=True,
                ),
            ),
        ),
        data=_stringify_data(data),
    )

    try:
        return messaging.send(msg)
    except (messaging.UnregisteredError, messaging.SenderIdMismatchError) as exc:
        raise InvalidFcmTokenError(str(exc)) from exc


def send_mobile_push_notification(
    *,
    fcm_token: str,
    title: str,
    body: str,
    data: dict | None = None,
) -> str:
    _require_firebase_enabled()
    msg = _build_mobile_message(fcm_token=fcm_token, title=title, body=body, data=data)

    try:
        return messaging.send(msg)
    except (messaging.UnregisteredError, messaging.SenderIdMismatchError) as exc:
        raise InvalidFcmTokenError(str(exc)) from exc
