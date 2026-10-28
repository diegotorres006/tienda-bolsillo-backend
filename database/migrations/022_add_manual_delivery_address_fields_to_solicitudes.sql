BEGIN;

ALTER TABLE public.solicitudes
    ADD COLUMN IF NOT EXISTS direccion_provincia_id integer,
    ADD COLUMN IF NOT EXISTS direccion_canton_id integer,
    ADD COLUMN IF NOT EXISTS direccion_parroquia_id integer,
    ADD COLUMN IF NOT EXISTS direccion_calle_principal character varying(150),
    ADD COLUMN IF NOT EXISTS direccion_calle_secundaria character varying(150),
    ADD COLUMN IF NOT EXISTS direccion_numero_casa character varying(20),
    ADD COLUMN IF NOT EXISTS direccion_referencia text;

ALTER TABLE public.solicitudes
    ADD CONSTRAINT fk_solicitudes_direccion_provincia
    FOREIGN KEY (direccion_provincia_id)
    REFERENCES public.provincias(id)
    ON DELETE RESTRICT;

ALTER TABLE public.solicitudes
    ADD CONSTRAINT fk_solicitudes_direccion_canton
    FOREIGN KEY (direccion_canton_id)
    REFERENCES public.cantones(id)
    ON DELETE RESTRICT;

ALTER TABLE public.solicitudes
    ADD CONSTRAINT fk_solicitudes_direccion_parroquia
    FOREIGN KEY (direccion_parroquia_id)
    REFERENCES public.parroquias(id)
    ON DELETE RESTRICT;

CREATE INDEX IF NOT EXISTS idx_solicitudes_direccion_geo_ids
    ON public.solicitudes USING btree (direccion_provincia_id, direccion_canton_id, direccion_parroquia_id);

COMMENT ON COLUMN public.solicitudes.direccion_provincia_id IS 'Provincia de direccion manual de entrega para la solicitud.';
COMMENT ON COLUMN public.solicitudes.direccion_canton_id IS 'Canton de direccion manual de entrega para la solicitud.';
COMMENT ON COLUMN public.solicitudes.direccion_parroquia_id IS 'Parroquia de direccion manual de entrega para la solicitud.';
COMMENT ON COLUMN public.solicitudes.direccion_calle_principal IS 'Calle principal de direccion manual de entrega para la solicitud.';
COMMENT ON COLUMN public.solicitudes.direccion_calle_secundaria IS 'Calle secundaria de direccion manual de entrega para la solicitud.';
COMMENT ON COLUMN public.solicitudes.direccion_numero_casa IS 'Numero de casa de direccion manual de entrega para la solicitud.';
COMMENT ON COLUMN public.solicitudes.direccion_referencia IS 'Referencia de direccion manual de entrega para la solicitud.';

COMMIT;
