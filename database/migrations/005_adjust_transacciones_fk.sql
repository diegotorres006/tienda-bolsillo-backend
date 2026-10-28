-- ============================================================
-- Ajuste de FK en transacciones para romper circularidad y
-- permitir inserciones sin orden asociada.
-- - Hace orden_id nullable
-- - Re crea la FK como DEFERRABLE INITIALLY DEFERRED
-- - Usa ON DELETE SET NULL para consistencia
-- ============================================================

BEGIN;

-- Eliminar la FK existente si aplica
ALTER TABLE transacciones DROP CONSTRAINT IF EXISTS transacciones_orden_id_fkey;

-- Permitir valores NULL en orden_id
ALTER TABLE transacciones ALTER COLUMN orden_id DROP NOT NULL;

-- Re crear FK deferrable (evita problemas de orden de inserción)
ALTER TABLE transacciones
  ADD CONSTRAINT transacciones_orden_id_fkey
  FOREIGN KEY (orden_id)
  REFERENCES ordenes(id)
  ON UPDATE CASCADE
  ON DELETE SET NULL
  DEFERRABLE INITIALLY DEFERRED;

COMMIT;