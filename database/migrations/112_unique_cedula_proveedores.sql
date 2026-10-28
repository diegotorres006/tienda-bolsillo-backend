-- ============================================================
-- MIGRACIÓN 112 - UNIQUE en proveedores.cedula
-- ============================================================
-- `proveedores.ruc` ya es UNIQUE, pero `proveedores.cedula` (cédula del
-- representante legal, o del propio proveedor si es persona Natural) no
-- tenía ninguna constraint de unicidad a nivel de BD -- la unicidad
-- dependía solo de un SELECT sin lock en signup_service.py /
-- identity_update_service.py, así que dos registros concurrentes con la
-- misma cédula podían pasar ambos ese chequeo antes de que cualquiera
-- hiciera commit.
--
-- Postgres permite múltiples NULL en una columna UNIQUE (igual que ya
-- ocurre con `ruc`), así que esto no afecta a los proveedores en Nivel 0
-- que todavía no completaron su cédula.
--
-- IMPORTANTE: si ya existen filas con `cedula` duplicada en la tabla, este
-- ALTER falla. Antes de correr en producción, verificar con:
--   SELECT cedula, COUNT(*) FROM proveedores
--    WHERE cedula IS NOT NULL GROUP BY cedula HAVING COUNT(*) > 1;
-- y resolver manualmente cualquier duplicado que aparezca.
--
-- Es re-ejecutable: usa IF NOT EXISTS.
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conname = 'uq_proveedores_cedula'
    ) THEN
        ALTER TABLE proveedores
            ADD CONSTRAINT uq_proveedores_cedula UNIQUE (cedula);
    END IF;
END $$;

COMMIT;
