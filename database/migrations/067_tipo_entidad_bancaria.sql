-- =============================================================================
-- MIGRACION 067 - TIPO DE ENTIDAD BANCARIA (banco / cooperativa / mutualista)
-- =============================================================================
-- Regla de negocio: solo un Banco ofrece cuenta Corriente; cooperativas y
-- mutualistas solo ofrecen Ahorros. Agrega "tipo_entidad" a public.bancos
-- para que el formulario de cuenta bancaria filtre el tipo de cuenta según
-- la entidad elegida, en vez de mostrar Corriente siempre.
--
-- El backfill clasifica las 401 filas ya cargadas por el seeder v2 según el
-- prefijo del nombre ("BANCO ..." / "COOPERATIVA ..." / "MUTUALISTA ..."),
-- con dos excepciones explícitas que no siguen el prefijo:
--   BANECUADOR -> BANCO (banco público, sin el prefijo "BANCO")
--   JEP        -> COOPERATIVA (renombrada en la migración anterior, perdió
--                 el prefijo "COOPERATIVA" de su razón social)
-- =============================================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'tipo_entidad_bancaria_enum') THEN
        CREATE TYPE tipo_entidad_bancaria_enum AS ENUM ('BANCO', 'COOPERATIVA', 'MUTUALISTA');
    END IF;
END
$$;

ALTER TABLE public.bancos
    ADD COLUMN IF NOT EXISTS tipo_entidad tipo_entidad_bancaria_enum NOT NULL DEFAULT 'BANCO';

UPDATE public.bancos
SET tipo_entidad = CASE
    WHEN nombre_banco = 'BANECUADOR' THEN 'BANCO'::tipo_entidad_bancaria_enum
    WHEN nombre_banco = 'JEP' THEN 'COOPERATIVA'::tipo_entidad_bancaria_enum
    WHEN nombre_banco LIKE 'BANCO%' THEN 'BANCO'::tipo_entidad_bancaria_enum
    WHEN nombre_banco LIKE 'COOPERATIVA%' THEN 'COOPERATIVA'::tipo_entidad_bancaria_enum
    WHEN nombre_banco LIKE 'MUTUALISTA%' THEN 'MUTUALISTA'::tipo_entidad_bancaria_enum
    ELSE tipo_entidad
END;

COMMIT;
