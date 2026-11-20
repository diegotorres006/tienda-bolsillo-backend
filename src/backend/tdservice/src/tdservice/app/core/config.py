import os
from importlib import resources
from json import load
from typing import TypeVar, overload

from pydantic import BaseModel, Field, field_validator

T = TypeVar("T")


class AgoraConfig(BaseModel):
    appID: str | None = None
    appCertificate: str | None = None
    timeDurationSeconds: int | None = None


class RedisConfig(BaseModel):
    port: int | None = None
    password: str | None = None


class PostgresConfig(BaseModel):
    port: int | None = None
    name: str | None = None
    user: str | None = None
    password: str | None = None


class AppConfig(BaseModel):
    agora: AgoraConfig = Field(default_factory=AgoraConfig)
    redis: RedisConfig = Field(default_factory=RedisConfig)
    postgres: PostgresConfig = Field(default_factory=PostgresConfig)
    host: str | None = None

    chat_post_aceptacion_dias: int = 3
    jobs_hora_madrugada: int = 3
    notificaciones_dias_retencion: int = 14

    chat_post_aceptacion_minutos_test: int | None = None
    jobs_intervalo_segundos_test: int | None = None
    notificaciones_cleanup_intervalo_segundos_test: int | None = None
    notificaciones_segundos_retencion_test: int | None = None

    google_maps_api_key: str | None = None
    log_level: str = "INFO"

    # Sin default: un valor por omisión apuntaría a un ambiente y un comercio
    # concretos, y un despliegue mal configurado cobraría contra ellos en
    # silencio. Ausente = pasarela no configurada (ver DeunaService).
    deuna_api_key: str | None = None
    deuna_api_secret: str | None = None
    deuna_base_url: str | None = None
    deuna_point_of_sale: str | None = None


    # Reparto del ranking de ofertas. El cumplimiento entra con menos peso
    # que el precio a propósito: importa, pero no debe tapar una oferta
    # claramente más barata.
    peso_precio_oferta: float = 0.60
    peso_distancia_oferta: float = 0.25
    peso_cumplimiento_oferta: float = 0.15
    # Pedidos con desenlace que necesita un proveedor antes de que su
    # cumplimiento pese: sin esto, uno nuevo arrancaría en desventaja
    # permanente por no tener historia.
    cumplimiento_pedidos_gracia: int = 5
    chat_rate_limit_max: int = 30
    chat_rate_limit_window_segundos: int = 60
    # Los endpoints /check-email, /check-registration-availability y
    # /check-cedula-as-client no requieren sesion (necesario para el flujo
    # de registro) -- sin este limite, cualquiera puede usarlos para
    # probar cedulas/RUC/numeros de cuenta/emails uno por uno y enterarse
    # cuales ya estan registrados en la plataforma.
    auth_check_rate_limit_max: int = 20
    auth_check_rate_limit_window_segundos: int = 60
    max_document_size_bytes: int = 4 * 1024 * 1024

    @field_validator("agora", "redis", "postgres", mode="before")
    @classmethod
    def _default_when_absent(cls, v, info):
        if v is not None:
            return v
        defaults = {"agora": AgoraConfig, "redis": RedisConfig, "postgres": PostgresConfig}
        return defaults[info.field_name]()


@overload
def get_env(env_var: str, default: None = None) -> str | None: ...
@overload
def get_env[T](env_var: str, default: T) -> str | T: ...
def get_env(env_var: str, default=None):
    value = os.getenv(env_var)
    return value if value not in (None, "") else default


@overload
def get_env_int(env_var: str, default: None = None, positive_only: bool = False) -> int | None: ...
@overload
def get_env_int[T](env_var: str, default: T, positive_only: bool = False) -> int | T: ...
def get_env_int(env_var: str, default=None, positive_only: bool = False):
    value = get_env(env_var, default)
    if value in (None, ""):
        return default
    try:
        parsed = int(value)
    except (TypeError, ValueError) as exc:
        raise RuntimeError(f"{env_var} debe ser un entero") from exc
    if positive_only and parsed <= 0:
        raise RuntimeError(f"{env_var} debe ser mayor que 0")
    return parsed


@overload
def get_env_float(env_var: str, default: None = None) -> float | None: ...
@overload
def get_env_float[T](env_var: str, default: T) -> float | T: ...
def get_env_float(env_var: str, default=None):
    value = get_env(env_var, default)
    if value in (None, ""):
        return default
    return float(value)


def load_config_data(config_path: str) -> dict:
    mounted = os.getenv("TDSERVICE_CONFIG_FILE")
    if mounted:
        try:
            with open(mounted, encoding="utf-8") as f:
                data = load(f)
            if not isinstance(data, dict):
                raise ValueError
        except (OSError, ValueError):
            raise RuntimeError("TDSERVICE_CONFIG_FILE debe apuntar a un objeto JSON legible.") from None
        return data
    package_name = __package__.split(".")[0] if __package__ else "tdservice"
    try:
        with resources.files(package_name).joinpath(config_path).open(
            "r", encoding="utf-8"
        ) as f:
            return load(f)
    except FileNotFoundError:
        return {}


def _load_config(config_path: str) -> AppConfig:
    config = AppConfig(**load_config_data(config_path))

    config.host = get_env("DB_HOST", config.host)

    config.postgres.port = get_env_int("DB_PORT", config.postgres.port)
    config.postgres.name = get_env("DB_NAME", config.postgres.name)
    config.postgres.user = get_env("DB_USER", config.postgres.user)
    config.postgres.password = get_env("DB_PASSWORD", config.postgres.password)

    config.redis.port = get_env_int("REDIS_PORT", config.redis.port)
    config.redis.password = get_env("REDIS_PASSWORD", config.redis.password)

    config.agora.appID = get_env("AGORA_APP_ID", config.agora.appID)
    config.agora.appCertificate = get_env(
        "AGORA_APP_CERTIFICATE", config.agora.appCertificate
    )

    config.google_maps_api_key = get_env(
        "GOOGLE_MAPS_API_KEY",
        config.google_maps_api_key,
    )
    
    config.deuna_api_key = get_env("DEUNA_API_KEY", config.deuna_api_key)
    config.deuna_api_secret = get_env("DEUNA_API_SECRET", config.deuna_api_secret)
    config.deuna_base_url = get_env("DEUNA_BASE_URL", config.deuna_base_url)
    config.deuna_point_of_sale = get_env(
        "DEUNA_POINT_OF_SALE", config.deuna_point_of_sale
    )

    config.log_level = get_env("LOG_LEVEL", config.log_level)

    config.peso_precio_oferta = get_env_float("PESO_PRECIO_OFERTA", config.peso_precio_oferta)
    config.peso_distancia_oferta = get_env_float(
        "PESO_DISTANCIA_OFERTA", config.peso_distancia_oferta
    )
    config.peso_cumplimiento_oferta = get_env_float(
        "PESO_CUMPLIMIENTO_OFERTA", config.peso_cumplimiento_oferta
    )
    config.cumplimiento_pedidos_gracia = get_env_int(
        "CUMPLIMIENTO_PEDIDOS_GRACIA", config.cumplimiento_pedidos_gracia
    )
    config.chat_rate_limit_max = get_env_int("CHAT_RATE_LIMIT_MAX", config.chat_rate_limit_max)
    config.chat_rate_limit_window_segundos = get_env_int(
        "CHAT_RATE_LIMIT_WINDOW_SEGUNDOS", config.chat_rate_limit_window_segundos
    )
    config.auth_check_rate_limit_max = get_env_int(
        "AUTH_CHECK_RATE_LIMIT_MAX", config.auth_check_rate_limit_max
    )
    config.auth_check_rate_limit_window_segundos = get_env_int(
        "AUTH_CHECK_RATE_LIMIT_WINDOW_SEGUNDOS",
        config.auth_check_rate_limit_window_segundos,
    )
    config.max_document_size_bytes = get_env_int(
        "MAX_DOCUMENT_SIZE_BYTES", config.max_document_size_bytes
    )

    config.chat_post_aceptacion_minutos_test = get_env_int(
        "CHAT_POST_ACEPTACION_MINUTOS_TEST",
        config.chat_post_aceptacion_minutos_test,
    )
    config.jobs_intervalo_segundos_test = get_env_int(
        "JOBS_INTERVALO_SEGUNDOS_TEST",
        config.jobs_intervalo_segundos_test,
    )
    config.notificaciones_cleanup_intervalo_segundos_test = get_env_int(
        "NOTIFICACIONES_CLEANUP_INTERVALO_SEGUNDOS_TEST",
        config.notificaciones_cleanup_intervalo_segundos_test,
    )
    config.notificaciones_segundos_retencion_test = get_env_int(
        "NOTIFICACIONES_SEGUNDOS_RETENCION_TEST",
        config.notificaciones_segundos_retencion_test,
    )

    return config


CONFIG_PATH = "config.json"
DB_CONFIG = _load_config(CONFIG_PATH)
