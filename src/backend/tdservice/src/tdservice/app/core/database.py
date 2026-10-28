from collections.abc import Generator
from typing import TypeVar

from sqlalchemy import create_engine
from sqlalchemy.engine import Engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from tdservice.app.core.config import DB_CONFIG

T = TypeVar("T")


def _require_config[T](value: T | None, env_var: str) -> T:
    """Falla rapido con un mensaje claro en vez de construir un db_url con
    literales "None" y dejar que create_engine falle con un error confuso."""
    if value is None:
        raise RuntimeError(f"{env_var} no esta configurado (variable de entorno requerida)")
    return value


# Credenciales de la base de datos desde config.json con fallback a variables de entorno
HOST: str = _require_config(DB_CONFIG.host, "DB_HOST")
PORT: int = _require_config(DB_CONFIG.postgres.port, "DB_PORT")
DB_NAME: str = _require_config(DB_CONFIG.postgres.name, "DB_NAME")
USER: str = _require_config(DB_CONFIG.postgres.user, "DB_USER")
PASSWORD: str = _require_config(DB_CONFIG.postgres.password, "DB_PASSWORD")

db_url: str = f"postgresql+psycopg://{USER}:{PASSWORD}@{HOST}:{PORT}/{DB_NAME}"

"""
Database Engine

Configuración orientada a concurrencia moderada con control explícito del pool
de conexiones. Dimensionado para soportar hasta 30 conexiones simultáneas
(pool_size + max_overflow).

"""

engine: Engine = create_engine(
    db_url,
    pool_size=10,
    max_overflow=20,
    pool_timeout=30,
    pool_recycle=1800,
    pool_pre_ping=True,
    # Ecuador (America/Guayaquil) es la hora de referencia del sistema --
    # se fuerza en cada conexion para que now()/CURRENT_TIMESTAMP en SQL
    # coincidan con datetime.now() en Python (ver TZ en api.py), sin
    # depender de que alguien haya corrido el ALTER DATABASE de la
    # migracion 051 contra esta base en particular.
    connect_args={"options": "-c timezone=America/Guayaquil"},
)

"""
Session Factory

Implementa el patrón Unit of Work por request. Cada sesión representa
un contexto transaccional independiente vinculado al engine.
"""

SessionLocal: sessionmaker[Session] = sessionmaker(
    bind=engine,
    autocommit=False,
    autoflush=False,
)


class Base(DeclarativeBase):
    pass


def get_db() -> Generator[Session, None, None]:
    """
    Generador de sesiones de base de datos para inyección de dependencias en FastAPI.

    Ciclo de vida:
    1. Crea una nueva sesión local para la petición entrante.
    2. Entrega (yield) la sesión al endpoint que la solicitó.
    3. Pausa la ejecución mientras el endpoint procesa la lógica.
    4. Al finalizar (finally), cierra la sesión automáticamente, liberando la conexión al pool.

    """
    db_session: Session = SessionLocal()
    try:
        yield db_session
    finally:
        db_session.close()
