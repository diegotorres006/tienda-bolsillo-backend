-- ============================================================
-- MIGRACIÓN 052 - Reparación idempotente de planes/suscripciones
-- ============================================================
-- La migración 049 asumía que la tabla legado "suscripciones" ya existía
-- en la base real (creada fuera de este repo de migraciones). En bases
-- donde esa tabla nunca existió, el guard de seguridad del inicio de 049
-- (`SELECT 1 FROM suscripciones LIMIT 1`) fallaba con "relation
-- suscripciones does not exist", abortando toda la transacción antes de
-- crear nada. Una ejecución manual posterior, parcial o repetida contra
-- ese error dejó la base en un estado intermedio inconsistente (a veces
-- "planes" existía sin "suscripciones", a veces ninguna de las dos).
--
-- Esta migración es puramente aditiva e idempotente: usa IF NOT EXISTS /
-- guards en pg_type para poder correrse sin importar en qué punto haya
-- quedado la base (incluida una base donde 049 ya se aplicó bien, donde
-- esto no hace nada).
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'tipo_plan_enum') THEN
        CREATE TYPE tipo_plan_enum AS ENUM (
            'FREEMIUM', 'PREMIUM_ANUAL', 'PREMIUM_SEMESTRAL', 'PREMIUM_MENSUAL'
        );
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_suscripcion_enum') THEN
        CREATE TYPE estado_suscripcion_enum AS ENUM (
            'ACTIVA', 'VENCIDA', 'CANCELADA', 'PERIODO_GRACIA', 'PENDIENTE_PAGO'
        );
    END IF;
END
$$;

CREATE TABLE IF NOT EXISTS planes (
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

CREATE TABLE IF NOT EXISTS suscripciones (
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

CREATE INDEX IF NOT EXISTS idx_suscripciones_proveedor_id ON suscripciones (proveedor_id);

CREATE TABLE IF NOT EXISTS historial_pagos (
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

CREATE INDEX IF NOT EXISTS idx_historial_pagos_suscripcion_id ON historial_pagos (suscripcion_id);

-- Seed de planes (no-op si ya existen, gracias al UNIQUE en "tipo").
INSERT INTO planes (tipo, nombre, descripcion, precio, duracion_dias, dias_prueba_gratis, is_active) VALUES
    ('FREEMIUM', 'Freemium', 'Plan gratuito de adopción inicial, 90 días de prueba', 0.00, NULL, 90, TRUE),
    ('PREMIUM_ANUAL', 'Premium Anual', 'El plan completo para crecer, facturado una vez al año', 39.99, 365, 0, TRUE),
    ('PREMIUM_SEMESTRAL', 'Premium Semestral', 'El plan completo para crecer, facturado cada seis meses', 24.99, 180, 0, TRUE),
    ('PREMIUM_MENSUAL', 'Premium Mensual', 'El plan completo para crecer, facturado cada mes', 4.99, 30, 0, TRUE)
ON CONFLICT (tipo) DO NOTHING;

-- Backfill: cualquier proveedor existente sin suscripción arranca con
-- freemium activa (evita bloquear POST /offers/ para proveedores creados
-- durante la ventana en que 049 estuvo rota).
INSERT INTO suscripciones (proveedor_id, plan_id, estado, fecha_inicio, fecha_vencimiento, renovacion_automatica)
SELECT
    p.id,
    (SELECT id FROM planes WHERE tipo = 'FREEMIUM'),
    'ACTIVA',
    now(),
    now() + ((SELECT dias_prueba_gratis FROM planes WHERE tipo = 'FREEMIUM') || ' days')::interval,
    FALSE
FROM proveedores p
WHERE NOT EXISTS (
    SELECT 1 FROM suscripciones s WHERE s.proveedor_id = p.id
);

COMMIT;
