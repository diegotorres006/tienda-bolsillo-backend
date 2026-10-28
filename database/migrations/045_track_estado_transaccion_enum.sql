-- ============================================================
-- MIGRACIÓN 045 - Registrar estado_transaccion_enum (traza faltante)
-- ============================================================
-- La tabla "transacciones" (y su columna "estado") es parte del esquema
-- base anterior al inicio del versionado de database/migrations/: no
-- existe ninguna migración rastreada que cree la tabla ni el tipo
-- "estado_transaccion_enum" que usa. El modelo SQLAlchemy
-- (app/models/Transaccion.py) lo declara con create_type=False, es decir,
-- asume que el tipo ya existe en la base real con estos 3 valores — pero
-- hasta ahora esa suposición no quedaba documentada en ningún archivo
-- versionado, a diferencia de estado_oferta_enum/estado_solicitud_enum
-- (migración 043) y estado_entrega_enum (migración 020).
--
-- Esta migración es puramente declarativa/idempotente: en cualquier
-- entorno con datos reales el tipo ya existe y este bloque no hace nada.
-- Solo crea el tipo desde cero en un entorno nuevo (dev/CI) levantado
-- exclusivamente a partir de database/migrations/, donde hasta ahora
-- "estado_transaccion_enum" nunca se creaba.
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_transaccion_enum') THEN
        CREATE TYPE estado_transaccion_enum AS ENUM ('PENDIENTE', 'VERIFICADO', 'CANCELADO');
    END IF;
END
$$;

COMMIT;
