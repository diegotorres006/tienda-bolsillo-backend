-- ============================================================
-- MIGRACIÓN 044 - Eliminar el tipo legado estado_enum
-- ============================================================
-- Requiere haber aplicado y validado la migración 043 primero (todas las
-- columnas que usaban "estado_enum" ya fueron migradas a sus tipos por
-- contexto). Se separa de la 043 para poder revertir sin perder el tipo
-- viejo si algo falla al validar en un entorno real.
-- ============================================================

BEGIN;

DROP TYPE IF EXISTS estado_enum;

COMMIT;
