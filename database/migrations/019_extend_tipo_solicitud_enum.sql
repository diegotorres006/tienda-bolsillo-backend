-- =============================================================================
-- MIGRACION 019 - EXTENDER TIPO DE SOLICITUD
-- =============================================================================
-- Agrega valores para solicitudes PRODUCTO Y SERVICIO Y  OTRO TIPO.
-- =============================================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'tipo_solicitud_enum'
          AND e.enumlabel = 'PRODUCTO_Y_SERVICIO'
    ) THEN
        ALTER TYPE tipo_solicitud_enum ADD VALUE 'PRODUCTO_Y_SERVICIO';
    END IF;
END $$;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'tipo_solicitud_enum'
          AND e.enumlabel = 'OTRO'
    ) THEN
        ALTER TYPE tipo_solicitud_enum ADD VALUE 'OTRO';
    END IF;
END $$;
