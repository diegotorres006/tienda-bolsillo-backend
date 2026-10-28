import os

import redis
from redis.client import Redis
from redis.exceptions import ConnectionError, TimeoutError


# Cargar credenciales desde variables de entorno
REDIS_HOST: str = os.getenv("REDIS_HOST", "localhost")
REDIS_PORT: int = int(os.getenv("REDIS_PORT", "6379"))
REDIS_DB: int = int(os.getenv("REDIS_DB", "0"))
USERNAME: str = os.getenv("REDIS_USER", "default")
REDIS_PASSWORD: str = os.getenv("REDIS_PASSWORD", "Password")


def test_redis_connection() -> None:
    try:
        # Crear conexión
        r: Redis = redis.Redis(
            host=REDIS_HOST,
            port=REDIS_PORT,
            db=REDIS_DB,
            username=USERNAME,
            password=REDIS_PASSWORD,
            socket_connect_timeout=3,
            socket_timeout=3,
            decode_responses=True,
        )

        # Hacer un ping para validar la conexion
        r.ping()
        print("Conexión a Redis exitosa.")

        # Agregar valor de prueba
        if r.set("aplicacion", "Tienda Bolsillo"):
            print("Valor agregado.")

        # Leer valor de prueba
        valor: str = str(r.get("aplicacion"))
        print("Valor leído:", valor)

        # Eliminar valor de prueba
        r.delete("aplicacion")

    except (ConnectionError, TimeoutError) as e:
        print(
            f"Error: No se pudo conectar a Redis en {REDIS_HOST}:{REDIS_PORT} (DB={REDIS_DB}, USER={USERNAME})"
        )
        raise e
    except Exception as e:
        raise e


if __name__ == "__main__":
    test_redis_connection()
