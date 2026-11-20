-- MIGRACION 117 - Unificar password_resets a TIMESTAMPTZ.
-- Las fechas heredadas se interpretan una sola vez como America/Guayaquil.
BEGIN;

DO $$
DECLARE
    legacy_column TEXT;
BEGIN
    -- Invalidar codigos antiguos solo cuando todavia hay fechas sin zona.
    -- Una segunda ejecucion no debe invalidar codigos nuevos ni mover fechas.
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = current_schema()
          AND table_name = 'password_resets'
          AND column_name IN ('expires_at', 'used_at', 'created_at', 'updated_at')
          AND data_type = 'timestamp without time zone'
    ) THEN
        FOR legacy_column IN
            SELECT column_name FROM information_schema.columns
            WHERE table_schema = current_schema()
              AND table_name = 'password_resets'
              AND column_name IN ('expires_at', 'used_at', 'created_at', 'updated_at')
              AND data_type = 'timestamp without time zone'
        LOOP
            EXECUTE format(
                'ALTER TABLE password_resets ALTER COLUMN %I TYPE TIMESTAMPTZ USING (%I AT TIME ZONE ''America/Guayaquil'')',
                legacy_column, legacy_column
            );
        END LOOP;

        UPDATE password_resets
        SET estado = 'INACTIVO', updated_at = NOW()
        WHERE estado = 'ACTIVO' AND used_at IS NULL;
    END IF;
END $$;

ALTER TABLE password_resets
    ALTER COLUMN created_at SET DEFAULT NOW(),
    ALTER COLUMN updated_at SET DEFAULT NOW();

COMMIT;
