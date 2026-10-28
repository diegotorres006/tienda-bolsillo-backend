-- ============================================================
-- MIGRACIÓN 049 - Suscripciones de proveedores (planes + pagos Deuna)
-- ============================================================
-- La integración del motor de pagos Deuna (backend) agregó modelos
-- SQLAlchemy (Plan, SuscripcionNegocio, HistorialPago) sin migración:
-- apuntaban a tablas "planes", "suscripciones_negocio" y "historial_pagos"
-- inexistentes. El endpoint POST /offers/ empezó a consultar
-- current_user.proveedor.suscripcion en cada creación de oferta, lo que
-- producía un 500 (relation does not exist) en cualquier entorno donde el
-- esquema solo se aplica vía estas migraciones.
--
-- Ya existía en la base real una tabla "suscripciones" (sin modelo Python,
-- ver migración 043) con sus propios tipos estado_suscripcion_enum /
-- tipo_plan_enum, vacía y con una estructura distinta (sin catálogo de
-- planes ni bitácora de pagos) — insuficiente para lo que Deuna necesita
-- (precios editables desde el dashboard admin, historial de transacciones).
-- Esta migración reemplaza esa tabla vieja (vacía, sin código que la use)
-- por el esquema nuevo, reutilizando el nombre correcto "suscripciones" y
-- los nombres de tipo ya existentes.
-- ============================================================

BEGIN;

-- 0. Guardia de seguridad: abortar si la tabla vieja tiene datos reales.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM suscripciones LIMIT 1) THEN
        RAISE EXCEPTION 'Migracion 049 abortada: la tabla suscripciones ya tiene filas, revisar manualmente antes de reemplazarla';
    END IF;
END
$$;

-- 1. Reemplazar la tabla legado y sus tipos (vacía, sin modelo Python que
--    dependiera de ellos hasta este commit).
DROP TABLE IF EXISTS suscripciones;
DROP TYPE IF EXISTS estado_suscripcion_enum;
DROP TYPE IF EXISTS tipo_plan_enum;

CREATE TYPE tipo_plan_enum AS ENUM (
    'FREEMIUM', 'PREMIUM_ANUAL', 'PREMIUM_SEMESTRAL', 'PREMIUM_MENSUAL'
);

-- PENDIENTE_PAGO: pago iniciado en Deuna, aún sin confirmar. Distinto de
-- PERIODO_GRACIA, que es el freemium inicial de adopción.
CREATE TYPE estado_suscripcion_enum AS ENUM (
    'ACTIVA', 'VENCIDA', 'CANCELADA', 'PERIODO_GRACIA', 'PENDIENTE_PAGO'
);

-- 2. Catálogo de planes (precio/duración editables desde el dashboard admin
--    en vez de hardcodeados en el backend). "precio" es el precio total del
--    período de "duracion_dias" (no necesariamente mensual: el anual y el
--    semestral cobran una sola vez por todo el período) — no incluye IVA,
--    que se aplica al cobrar en tiendabolsillo.com. duracion_dias es NULL
--    para FREEMIUM (no se compra, ver dias_prueba_gratis).
CREATE TABLE planes (
    id SERIAL PRIMARY KEY,
    tipo tipo_plan_enum NOT NULL UNIQUE,
    nombre VARCHAR(100) NOT NULL,
    descripcion VARCHAR(255),
    precio NUMERIC(10, 2) NOT NULL,
    duracion_dias INTEGER,
    dias_prueba_gratis INTEGER NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now()
);

-- 3. Suscripción vigente de cada proveedor.
CREATE TABLE suscripciones (
    id SERIAL PRIMARY KEY,
    proveedor_id INTEGER NOT NULL REFERENCES proveedores(id),
    plan_id INTEGER NOT NULL REFERENCES planes(id),
    estado estado_suscripcion_enum NOT NULL DEFAULT 'PERIODO_GRACIA',
    fecha_inicio TIMESTAMP NOT NULL DEFAULT now(),
    fecha_vencimiento TIMESTAMP,
    renovacion_automatica BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX idx_suscripciones_proveedor_id ON suscripciones (proveedor_id);

-- 4. Bitácora de intentos/transacciones de pago vía Deuna.
CREATE TABLE historial_pagos (
    id SERIAL PRIMARY KEY,
    suscripcion_id INTEGER NOT NULL REFERENCES suscripciones(id),
    transaccion_id_deuna VARCHAR(100) UNIQUE,
    monto NUMERIC(10, 2) NOT NULL,
    moneda VARCHAR(3) NOT NULL DEFAULT 'USD',
    estado_pago VARCHAR(50) NOT NULL DEFAULT 'PENDING',
    deeplink VARCHAR(255),
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX idx_historial_pagos_suscripcion_id ON historial_pagos (suscripcion_id);

-- 5. Seed de planes. Precios de los planes Premium tomados del mockup de
--    pricing (anual/semestral/mensual) — no incluyen IVA, que se suma al
--    cobrar en tiendabolsillo.com.
INSERT INTO planes (tipo, nombre, descripcion, precio, duracion_dias, dias_prueba_gratis, is_active) VALUES
    ('FREEMIUM', 'Freemium', 'Plan gratuito de adopción inicial, 90 días de prueba', 0.00, NULL, 90, TRUE),
    ('PREMIUM_ANUAL', 'Premium Anual', 'El plan completo para crecer, facturado una vez al año', 39.99, 365, 0, TRUE),
    ('PREMIUM_SEMESTRAL', 'Premium Semestral', 'El plan completo para crecer, facturado cada seis meses', 24.99, 180, 0, TRUE),
    ('PREMIUM_MENSUAL', 'Premium Mensual', 'El plan completo para crecer, facturado cada mes', 4.99, 30, 0, TRUE);

-- 6. Backfill: cada proveedor existente arranca con una suscripción
--    freemium activa desde hoy, para que nadie quede bloqueado por el
--    gate de POST /offers/ el día que se despliegue esta migración.
INSERT INTO suscripciones (proveedor_id, plan_id, estado, fecha_inicio, fecha_vencimiento, renovacion_automatica)
SELECT
    p.id,
    (SELECT id FROM planes WHERE tipo = 'FREEMIUM'),
    'ACTIVA',
    now(),
    now() + ((SELECT dias_prueba_gratis FROM planes WHERE tipo = 'FREEMIUM') || ' days')::interval,
    FALSE
FROM proveedores p;

COMMIT;
