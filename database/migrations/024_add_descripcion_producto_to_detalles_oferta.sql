BEGIN;

ALTER TABLE public.detalles_oferta
  ADD COLUMN IF NOT EXISTS descripcion_producto TEXT;

ALTER TABLE public.detalles_oferta
  ADD CONSTRAINT IF NOT EXISTS chk_detalles_oferta_descripcion_len
    CHECK (descripcion_producto IS NULL OR char_length(descripcion_producto) <= 50);

COMMENT ON COLUMN public.detalles_oferta.descripcion_producto IS 'Descripción corta del ítem ofertado (medidas, especificaciones, etc.). Máx 50 caracteres.';

COMMIT;
