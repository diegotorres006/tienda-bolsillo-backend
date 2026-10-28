import os
import sys
import socket
from typing import List, Tuple, Any

import psycopg2
from psycopg2 import OperationalError, sql
from psycopg2.extensions import connection as PgConnection
from psycopg2.extensions import cursor as PgCursor

# Credenciales cargadas desde variables de entorno
HOST: str = os.getenv("DB_HOST", "localhost")
PORT: int = int(os.getenv("DB_PORT", "5432"))
DB_NAME: str = os.getenv("DB_NAME", "nombre_bd")
USER: str = os.getenv("DB_USER", "postgres")
PASSWORD: str = os.getenv("DB_PASSWORD", "postgres")

# Tabla sobre la que se ejecutarán las pruebas
TABLE_NAME: str = "test_permisos"


def ping_database(host: str, port: int, timeout: int = 3) -> bool:
    """Verifica si el puerto está abierto antes de intentar conectar."""
    try:
        with socket.create_connection((host, port), timeout=timeout):
            print(f"Ping exitoso: {host}:{port} está accesible")
            return True
    except OSError as e:
        raise RuntimeError(f"No se pudo hacer ping a {host}:{port}") from e


def run_permission_tests(conn: PgConnection) -> None:
    """Prueba creación de tabla, inserción, consulta y eliminación."""
    cur: PgCursor = conn.cursor()

    def table_exists(table_name: str) -> bool:
        cur.execute(
            """
            SELECT EXISTS (
                SELECT 1
                FROM information_schema.tables
                WHERE table_schema = 'public' AND table_name = %s
            )
            """,
            (table_name,),
        )

        result = cur.fetchone()
        if result is None:
            return False

        return bool(result[0])

    # El try-catch es necesario para que la conexion a la base de datos no se quede abierta en caso de que falle alguno de los querys
    try:
        # Eliminamos la tabla en caso de que exista para mantener la prueba idempotente.
        cur.execute(
            sql.SQL("DROP TABLE IF EXISTS {}").format(sql.Identifier(TABLE_NAME))
        )
        conn.commit()

        # Crear tabla
        cur.execute(
            sql.SQL(
                """
                CREATE TABLE {} (
                    id SERIAL PRIMARY KEY,
                    nombre VARCHAR(100) NOT NULL
                )
            """
            ).format(sql.Identifier(TABLE_NAME))
        )
        conn.commit()

        if not table_exists(TABLE_NAME):
            raise RuntimeError("No se pudo crear la tabla.")

        print("Tabla creada exitosamente.")

        # Insertar 2 registros en la tabla
        cur.execute(
            sql.SQL("INSERT INTO {} (nombre) VALUES (%s), (%s)").format(
                sql.Identifier(TABLE_NAME)
            ),
            ("Luis", "Ana"),
        )
        print("Registros insertados correctamente.")

        # Consultar los registros para ver si se crearon correctamente
        cur.execute(sql.SQL("SELECT * FROM {}").format(sql.Identifier(TABLE_NAME)))
        rows: List[Tuple[Any, ...]] = cur.fetchall()

        print("Registros de la tabla:")
        for row in rows:
            print("   ", row)

        if len(rows) != 2:
            raise RuntimeError("Los registros insertados no coinciden.")

        # Eliminar un registro
        cur.execute(
            sql.SQL("DELETE FROM {} WHERE nombre = %s").format(
                sql.Identifier(TABLE_NAME)
            ),
            ("Luis",),
        )
        print("Registro eliminado (Luis).")

        conn.commit()
        print("Pruebas de permisos finalizadas correctamente.")

    except Exception as e:
        conn.rollback()
        print("Error durante las pruebas de permisos:", e)
        raise
    finally:
        cur.close()


def test_postgres_connection() -> None:
    """Intenta conectarse a PostgreSQL si el ping fue exitoso."""
    ping_database(HOST, PORT)

    try:
        conn: PgConnection = psycopg2.connect(
            host=HOST, port=PORT, database=DB_NAME, user=USER, password=PASSWORD
        )
        print("Conexión exitosa a PostgreSQL")

        with conn.cursor():
            print("\nIniciando pruebas de permisos...\n")
            run_permission_tests(conn)

        conn.close()

    except OperationalError as e:
        print("Error al conectar a PostgreSQL:", e)
        raise
    except Exception as e:
        print("Error inesperado:", e)
        raise


if __name__ == "__main__":
    test_postgres_connection()
    sys.exit(0)
