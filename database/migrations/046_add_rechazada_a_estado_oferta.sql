-- =============================================================================
-- MIGRACION 046 - AGREGAR ESTADO RECHAZADA A OFERTAS
-- =============================================================================
-- El cliente ahora puede rechazar explícitamente una oferta individual
-- (swipe hacia la izquierda), distinto de INACTIVO (efecto colateral
-- automático al aceptar otra oferta de la misma solicitud) y de CANCELADA
-- (el proveedor cancela su propia oferta).
-- =============================================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'estado_oferta_enum'
          AND e.enumlabel = 'RECHAZADA'
    ) THEN
        ALTER TYPE estado_oferta_enum ADD VALUE 'RECHAZADA';
    END IF;
END $$;
