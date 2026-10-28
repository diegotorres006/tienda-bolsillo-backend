-- ============================================================
-- MIGRACIÓN 043 - Separar el enum global estado_enum por contexto
-- ============================================================
-- El tipo "estado_enum" era compartido por 15 columnas de 13 tablas sin
-- relación de negocio entre sí (usuarios, ofertas, solicitudes, direcciones,
-- documentos, cuentas, bancos, etc.), lo que permitía asignar valores sin
-- sentido en un contexto (ej. Direccion.estado = 'ACEPTADA') y generaba
-- ramas de UI inalcanzables en el frontend (Oferta/Solicitud nunca podían
-- llegar a 'CANCELADA'/'EXPIRADA' porque esos valores no existían).
--
-- Esta migración crea un tipo ENUM propio por contexto y migra cada
-- columna a su nuevo tipo, preservando los valores existentes. El tipo
-- legado "estado_enum" NO se elimina aquí (ver migración 044) para poder
-- validar en desarrollo antes de un cambio irreversible.
-- ============================================================

BEGIN;

-- 1. Renombrar el tipo existente de SolicitudActualizacionIdentidad para
--    liberar el nombre "estado_solicitud_enum", que pasa a representar el
--    ciclo de vida de la tabla "solicitudes" (más intuitivo para ese nombre).
ALTER TYPE estado_solicitud_enum RENAME TO estado_solicitud_actualizacion_enum;

-- 2. Crear los tipos nuevos (idempotente)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_usuario_enum') THEN
        CREATE TYPE estado_usuario_enum AS ENUM ('ACTIVO', 'INACTIVO', 'PENDIENTE');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_proveedor_enum') THEN
        CREATE TYPE estado_proveedor_enum AS ENUM ('ACTIVO', 'PENDIENTE');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_local_enum') THEN
        CREATE TYPE estado_local_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_documento_enum') THEN
        CREATE TYPE estado_documento_enum AS ENUM ('PENDIENTE', 'VERIFICADO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_banco_enum') THEN
        CREATE TYPE estado_banco_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_cuenta_enum') THEN
        CREATE TYPE estado_cuenta_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_cliente_enum') THEN
        CREATE TYPE estado_cliente_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_telefono_enum') THEN
        CREATE TYPE estado_telefono_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_direccion_enum') THEN
        CREATE TYPE estado_direccion_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_catalogo_geografico_enum') THEN
        CREATE TYPE estado_catalogo_geografico_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_password_reset_enum') THEN
        CREATE TYPE estado_password_reset_enum AS ENUM ('ACTIVO', 'INACTIVO');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_oferta_enum') THEN
        CREATE TYPE estado_oferta_enum AS ENUM (
            'ACTIVO', 'ACEPTADA', 'EN_PROCESO', 'COMPLETADA', 'CANCELADA', 'INACTIVO'
        );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_solicitud_enum') THEN
        CREATE TYPE estado_solicitud_enum AS ENUM (
            'ACTIVO', 'ACEPTADA', 'CERRADO', 'CANCELADA', 'EXPIRADA'
        );
    END IF;
    -- "partners" no tiene modelo SQLAlchemy (FK sin mapear en Direccion/
    -- Documento/Telefono) ni filas hoy; se conserva el conjunto completo
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_partner_enum') THEN
        CREATE TYPE estado_partner_enum AS ENUM (
            'ACTIVO', 'INACTIVO', 'PENDIENTE', 'VERIFICADO', 'BLOQUEADO'
        );
    END IF;
END
$$;

-- 3. Eliminar temporalmente las vistas materializadas de KPIs que dependen
--    de "estado_enum" (no estaban registradas en database/migrations/,
--    solo existían en la base real) — se recrean al final con los tipos
--    nuevos, sin cambiar su lógica.
DROP MATERIALIZED VIEW IF EXISTS kpi_tiempo_ciclo_ciudad_categoria;
DROP MATERIALIZED VIEW IF EXISTS kpi_tiempo_ciclo_semanal;

-- 4. Migrar cada columna a su tipo nuevo (los valores existentes se
--    preservan vía cast por nombre; cada tipo nuevo es superconjunto de
--    los valores realmente usados hoy en esa columna).
ALTER TABLE usuarios
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_usuario_enum USING estado::text::estado_usuario_enum,
    ALTER COLUMN estado SET DEFAULT 'PENDIENTE';

ALTER TABLE proveedores
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_proveedor_enum USING estado::text::estado_proveedor_enum,
    ALTER COLUMN estado SET DEFAULT 'PENDIENTE';

ALTER TABLE locales_proveedor
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_local_enum USING estado::text::estado_local_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE documentos
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_documento_enum USING estado::text::estado_documento_enum,
    ALTER COLUMN estado SET DEFAULT 'PENDIENTE';

ALTER TABLE bancos
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_banco_enum USING estado::text::estado_banco_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE cuentas
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_cuenta_enum USING estado::text::estado_cuenta_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE clientes
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_cliente_enum USING estado::text::estado_cliente_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE telefonos
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_telefono_enum USING estado::text::estado_telefono_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE direcciones
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_direccion_enum USING estado::text::estado_direccion_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE provincias
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_catalogo_geografico_enum USING estado::text::estado_catalogo_geografico_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE cantones
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_catalogo_geografico_enum USING estado::text::estado_catalogo_geografico_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE parroquias
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_catalogo_geografico_enum USING estado::text::estado_catalogo_geografico_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE password_resets
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_password_reset_enum USING estado::text::estado_password_reset_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE ofertas
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_oferta_enum USING estado::text::estado_oferta_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

-- Datos heredados: existen solicitudes con estado = 'COMPLETADA' o
-- 'EN_PROCESO', valores que ningún código actual asigna a Solicitud (ver
-- request_service.py:_OFERTA_A_SOLICITUD_ESTADO, que solo mapea ACEPTADA;
-- ambos son exclusivos del ciclo de vida de Oferta/Entrega). Se normalizan
-- a ACEPTADA antes del cast para no perder el nuevo tipo, alineado con la
-- regla vigente de que la Solicitud no avanza más allá de ACEPTADA cuando
-- su Oferta progresa.
UPDATE solicitudes SET estado = 'ACEPTADA' WHERE estado::text IN ('COMPLETADA', 'EN_PROCESO');

ALTER TABLE solicitudes
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_solicitud_enum USING estado::text::estado_solicitud_enum,
    ALTER COLUMN estado SET DEFAULT 'ACTIVO';

ALTER TABLE partners
    ALTER COLUMN estado DROP DEFAULT,
    ALTER COLUMN estado TYPE estado_partner_enum USING estado::text::estado_partner_enum,
    ALTER COLUMN estado SET DEFAULT 'PENDIENTE';

-- 5. Recrear las vistas materializadas de KPIs con los tipos nuevos
--    (misma lógica exacta, solo cambia el cast de ::estado_enum a
--    ::estado_solicitud_enum / ::estado_oferta_enum).
CREATE MATERIALIZED VIEW kpi_tiempo_ciclo_ciudad_categoria AS
WITH solicitud_categorias_fuente AS (
    SELECT s.id AS solicitud_id, s.categoria_id
    FROM solicitudes s
    WHERE s.categoria_id IS NOT NULL
    UNION
    SELECT sc.solicitud_id, sc.categoria_id
    FROM solicitud_categoria sc
), ciclos_detalle AS (
    SELECT
        s.id AS solicitud_id,
        o.id AS oferta_id,
        s.created_at AS fecha_solicitud,
        o.fecha_aceptacion,
        EXTRACT(epoch FROM o.fecha_aceptacion - s.created_at) / 3600.0 AS tiempo_ciclo_horas,
        COALESCE(ca.nombre, 'SIN_CIUDAD'::character varying) AS ciudad,
        COALESCE(pr.nombre, 'SIN_PROVINCIA'::character varying) AS provincia,
        COALESCE(cat.nombre, s.categoria_otro, 'SIN_CATEGORIA'::character varying) AS categoria
    FROM solicitudes s
    JOIN ofertas o ON o.solicitud_id = s.id
    LEFT JOIN clientes_direcciones cd ON cd.id = s.cliente_direccion_id
    LEFT JOIN cantones ca ON ca.id = cd.canton_id
    LEFT JOIN provincias pr ON pr.id = cd.provincia_id
    LEFT JOIN solicitud_categorias_fuente scf ON scf.solicitud_id = s.id
    LEFT JOIN categorias cat ON cat.id = scf.categoria_id
    WHERE s.estado = 'ACEPTADA'::estado_solicitud_enum
      AND o.estado = 'ACEPTADA'::estado_oferta_enum
      AND o.fecha_aceptacion IS NOT NULL
      AND o.fecha_aceptacion >= s.created_at
)
SELECT
    provincia,
    ciudad,
    categoria,
    count(*) AS total_casos,
    round(avg(tiempo_ciclo_horas), 2) AS promedio_horas,
    round(percentile_cont(0.5::double precision) WITHIN GROUP (ORDER BY (tiempo_ciclo_horas::double precision))::numeric, 2) AS mediana_horas,
    round(min(tiempo_ciclo_horas), 2) AS minimo_horas,
    round(max(tiempo_ciclo_horas), 2) AS maximo_horas
FROM ciclos_detalle d
GROUP BY provincia, ciudad, categoria
ORDER BY provincia, ciudad, categoria;

CREATE MATERIALIZED VIEW kpi_tiempo_ciclo_semanal AS
WITH ciclos AS (
    SELECT
        s.id AS solicitud_id,
        o.id AS oferta_id,
        s.created_at AS fecha_solicitud,
        o.fecha_aceptacion,
        EXTRACT(epoch FROM o.fecha_aceptacion - s.created_at) / 3600.0 AS tiempo_ciclo_horas
    FROM solicitudes s
    JOIN ofertas o ON o.solicitud_id = s.id
    WHERE s.estado = 'ACEPTADA'::estado_solicitud_enum
      AND o.estado = 'ACEPTADA'::estado_oferta_enum
      AND o.fecha_aceptacion IS NOT NULL
      AND o.fecha_aceptacion >= s.created_at
)
SELECT
    date_trunc('week'::text, fecha_aceptacion)::date AS semana_inicio,
    count(*) AS total_casos,
    round(avg(tiempo_ciclo_horas), 2) AS promedio_horas,
    round(percentile_cont(0.5::double precision) WITHIN GROUP (ORDER BY (tiempo_ciclo_horas::double precision))::numeric, 2) AS mediana_horas,
    round(min(tiempo_ciclo_horas), 2) AS minimo_horas,
    round(max(tiempo_ciclo_horas), 2) AS maximo_horas
FROM ciclos c
GROUP BY (date_trunc('week'::text, fecha_aceptacion))
ORDER BY (date_trunc('week'::text, fecha_aceptacion)::date);

COMMIT;

-- NOTA: el tipo legado "estado_enum" queda sin columnas que lo referencien
-- tras esta migración, pero se elimina en la migración 044 por separado,
-- una vez validado que esta migración funcionó correctamente.
