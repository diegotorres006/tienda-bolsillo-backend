-- ============================================================
-- Migración 035: Campos de representante legal en clientes jurídicos
-- ============================================================
-- Agrega columnas de representante legal a la tabla clientes
-- para soportar el registro de personas jurídicas.
-- ============================================================

BEGIN;

ALTER TABLE clientes
    ADD COLUMN IF NOT EXISTS tipo_identificacion_representante VARCHAR(20),
    ADD COLUMN IF NOT EXISTS numero_identificacion_representante VARCHAR(20),
    ADD COLUMN IF NOT EXISTS primer_nombre_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS segundo_nombre_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS apellido_paterno_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS apellido_materno_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS fecha_nacimiento_representante DATE,
    ADD COLUMN IF NOT EXISTS sexo_representante VARCHAR(1);

COMMIT;
