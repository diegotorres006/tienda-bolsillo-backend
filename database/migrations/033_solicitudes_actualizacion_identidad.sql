-- ============================================================
-- Migración 033: Flujo de aprobación diferida de identidad
-- ============================================================
-- Crea la tabla de staging para actualización de documentos
-- de identidad con revisión por administrador.
-- También agrega la FK en documentos y crea el enum de estado.
-- ============================================================

BEGIN;

-- 1. Crear el enum de estado de solicitud (si no existe)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_solicitud_enum') THEN
        CREATE TYPE estado_solicitud_enum AS ENUM ('PENDIENTE', 'APROBADO', 'RECHAZADO');
    END IF;
END
$$;

-- 2. Crear la tabla de solicitudes de actualización de identidad
CREATE TABLE IF NOT EXISTS solicitudes_actualizacion_identidad (
    id                        SERIAL PRIMARY KEY,
    cliente_id                INTEGER REFERENCES clientes(id) ON DELETE CASCADE,
    proveedor_id              INTEGER REFERENCES proveedores(id) ON DELETE CASCADE,
    pre_tipo_identificacion   VARCHAR(20),
    pre_numero_identificacion VARCHAR(20),
    pre_ruc                   VARCHAR(13),
    estado                    estado_solicitud_enum NOT NULL DEFAULT 'PENDIENTE',
    es_registro_inicial       BOOLEAN NOT NULL DEFAULT FALSE,
    motivo_rechazo            TEXT,
    revisado_por              INTEGER REFERENCES usuarios(id),
    fecha_revision            TIMESTAMP,
    created_at                TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at                TIMESTAMP NOT NULL DEFAULT NOW(),

    -- Solo un perfil por solicitud
    CONSTRAINT chk_un_solo_perfil CHECK (
        (cliente_id IS NOT NULL)::int + (proveedor_id IS NOT NULL)::int = 1
    )
);

CREATE INDEX IF NOT EXISTS idx_solicitudes_actualizacion_cliente
    ON solicitudes_actualizacion_identidad(cliente_id);
CREATE INDEX IF NOT EXISTS idx_solicitudes_actualizacion_proveedor
    ON solicitudes_actualizacion_identidad(proveedor_id);
CREATE INDEX IF NOT EXISTS idx_solicitudes_actualizacion_estado
    ON solicitudes_actualizacion_identidad(estado);

-- 3. Agregar FK en documentos hacia la solicitud de actualización
ALTER TABLE documentos
    ADD COLUMN IF NOT EXISTS solicitud_actualizacion_id INTEGER
    REFERENCES solicitudes_actualizacion_identidad(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_documentos_solicitud_actualizacion
    ON documentos(solicitud_actualizacion_id)
    WHERE solicitud_actualizacion_id IS NOT NULL;

-- 4. Eliminar el índice UNIQUE global de clientes.numero_identificacion
--    para permitir que la misma cédula exista como cliente Y como proveedor.
--    La unicidad por perfil se garantiza en la capa de servicio.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'clientes_numero_identificacion_key'
          AND contype = 'u'
    ) THEN
        ALTER TABLE clientes DROP CONSTRAINT clientes_numero_identificacion_key;
        -- Recrear como índice único (mismo efecto, más fácil de eliminar)
        CREATE UNIQUE INDEX IF NOT EXISTS uq_clientes_numero_identificacion
            ON clientes(numero_identificacion);
    END IF;
END
$$;

-- Nota: proveedores.ruc ya es UNIQUE por diseño (un RUC = un proveedor).
-- proveedores.cedula NO tiene constraint UNIQUE, se valida en servicio.



-- Migración 033: Agrega columna es_registro_inicial a solicitudes_actualizacion_identidad
-- Distingue entre solicitudes creadas durante el registro vs. actualizaciones posteriores.

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS es_registro_inicial BOOLEAN NOT NULL DEFAULT FALSE;


COMMIT;


