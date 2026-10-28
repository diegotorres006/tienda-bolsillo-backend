-- =============================================================================
-- MIGRACION 053 - AGREGAR ESTADOS RESERVADA Y EN_ESPERA A OFERTAS
-- =============================================================================
-- Aceptar una oferta deja de ser irreversible: la elegida queda RESERVADA
-- (adjudicada pero sin comprometer) y las competidoras quedan EN_ESPERA
-- (congeladas y recuperables) en vez de INACTIVO, que es terminal.
--
-- Si la reserva se libera, las EN_ESPERA vuelven a ACTIVO y el cliente no se
-- queda sin opciones. Solo cuando el pago se verifica -- el punto de no
-- retorno -- las competidoras pasan definitivamente a INACTIVO.
--
-- Las ofertas que ya estaban en ACEPTADA esperando pago se mantienen: el
-- codigo las sigue tratando como pendientes de pago junto a las RESERVADA.
-- =============================================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'estado_oferta_enum'
          AND e.enumlabel = 'RESERVADA'
    ) THEN
        ALTER TYPE estado_oferta_enum ADD VALUE 'RESERVADA';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'estado_oferta_enum'
          AND e.enumlabel = 'EN_ESPERA'
    ) THEN
        ALTER TYPE estado_oferta_enum ADD VALUE 'EN_ESPERA';
    END IF;
END $$;
