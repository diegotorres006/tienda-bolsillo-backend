-- ============================================================
-- Migration 029: Hacer opcionales nombre_comercial y vendedor_asignado
-- en proveedores para alinear frontend, backend y base de datos.
-- ============================================================

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'proveedores'
          AND column_name = 'nombre_comercial'
          AND is_nullable = 'NO'
    ) THEN
        ALTER TABLE public.proveedores
            ALTER COLUMN nombre_comercial DROP NOT NULL;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'proveedores'
          AND column_name = 'vendedor_asignado'
          AND is_nullable = 'NO'
    ) THEN
        ALTER TABLE public.proveedores
            ALTER COLUMN vendedor_asignado DROP NOT NULL;
    END IF;
END
$$;
