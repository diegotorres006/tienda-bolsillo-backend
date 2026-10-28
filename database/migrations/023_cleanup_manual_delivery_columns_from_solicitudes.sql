BEGIN;

ALTER TABLE public.solicitudes
    DROP CONSTRAINT IF EXISTS fk_solicitudes_direccion_provincia,
    DROP CONSTRAINT IF EXISTS fk_solicitudes_direccion_canton,
    DROP CONSTRAINT IF EXISTS fk_solicitudes_direccion_parroquia;

DROP INDEX IF EXISTS public.idx_solicitudes_direccion_geo_ids;

ALTER TABLE public.solicitudes
    DROP COLUMN IF EXISTS direccion_provincia_id,
    DROP COLUMN IF EXISTS direccion_canton_id,
    DROP COLUMN IF EXISTS direccion_parroquia_id,
    DROP COLUMN IF EXISTS direccion_calle_principal,
    DROP COLUMN IF EXISTS direccion_calle_secundaria,
    DROP COLUMN IF EXISTS direccion_numero_casa,
    DROP COLUMN IF EXISTS direccion_referencia;

COMMENT ON COLUMN public.solicitudes.cliente_direccion_id IS
'FK opcional a clientes_direcciones. Si es NULL, la solicitud no especifica direccion registrada.';

COMMIT;
