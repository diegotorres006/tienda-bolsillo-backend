-- ============================================================
-- Fix circular references between ordenes and transacciones
-- - Makes both FKs deferrable and columns nullable
-- - Recreates FKs with ON DELETE SET NULL
-- - Optionally renames column reated_at -> created_at (if present)
-- ============================================================

BEGIN;

-- Drop existing FKs to reorder
ALTER TABLE ordenes DROP CONSTRAINT IF EXISTS ordenes_transaccion_id_fkey;
ALTER TABLE transacciones DROP CONSTRAINT IF EXISTS transacciones_orden_id_fkey;

-- Allow NULLs to break circular insertion requirements
ALTER TABLE ordenes ALTER COLUMN transaccion_id DROP NOT NULL;
ALTER TABLE transacciones ALTER COLUMN orden_id DROP NOT NULL;

-- Recreate FKs as deferrable, with safer delete behavior
ALTER TABLE transacciones
  ADD CONSTRAINT transacciones_orden_id_fkey
  FOREIGN KEY (orden_id)
  REFERENCES ordenes(id)
  ON UPDATE CASCADE
  ON DELETE SET NULL
  DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ordenes
  ADD CONSTRAINT ordenes_transaccion_id_fkey
  FOREIGN KEY (transaccion_id)
  REFERENCES transacciones(id)
  ON UPDATE CASCADE
  ON DELETE SET NULL
  DEFERRABLE INITIALLY DEFERRED;

COMMIT;

-- Optional: fix typo in ordenes.created_at column name when present
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'ordenes' AND column_name = 'reated_at'
  ) THEN
    EXECUTE 'ALTER TABLE ordenes RENAME COLUMN reated_at TO created_at';
  END IF;
END $$ LANGUAGE plpgsql;
