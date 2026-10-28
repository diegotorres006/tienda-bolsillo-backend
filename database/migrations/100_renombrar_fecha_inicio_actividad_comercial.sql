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

ALTER TABLE proveedores
    RENAME COLUMN fecha_creacion_empresa TO fecha_inicio_actividad_comercial;

COMMIT;
