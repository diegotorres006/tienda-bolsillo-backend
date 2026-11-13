-- ============================================================
-- MIGRACIÓN 100 - Renombrar fecha_creacion_empresa a
-- fecha_inicio_actividad_comercial (Proveedor)
-- ============================================================
-- "Fecha de creación de la empresa" no tiene mucho sentido para un
-- proveedor de persona Natural (una persona no "crea una empresa"). El
-- concepto real que se pide -- y que coincide con lo que el SRI llama
-- "fecha de inicio de actividades" -- aplica igual a Natural y Jurídica,
-- así que se renombra la columna para que el nombre refleje eso en toda
-- la app.
--
-- No se toca solicitudes_actualizacion_identidad.pre_fecha_constitucion:
-- esa columna de staging es compartida con el Nivel 1 de Cliente
-- Jurídica, donde "fecha de constitución" sigue siendo el nombre
-- correcto -- solo se renombra lo específico de Proveedor.
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'proveedores'
          AND column_name = 'fecha_creacion_empresa'
    ) AND NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'proveedores'
          AND column_name = 'fecha_inicio_actividad_comercial'
    ) THEN
        ALTER TABLE proveedores
            RENAME COLUMN fecha_creacion_empresa TO fecha_inicio_actividad_comercial;
    END IF;
END $$;

COMMIT;
