BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_type WHERE typname = 'tipo_entrega_oferta_enum'
  ) THEN
    CREATE TYPE public.tipo_entrega_oferta_enum AS ENUM (
      'RETIRO_TIENDA',
      'ENVIO_DOMICILIO'
    );
  END IF;
END $$;

ALTER TABLE public.ofertas
  ADD COLUMN IF NOT EXISTS tiempo_retiro_tienda_minutos integer DEFAULT 0,
  ADD COLUMN IF NOT EXISTS tiempo_envio_domicilio_minutos integer,
  ADD COLUMN IF NOT EXISTS costo_envio_domicilio numeric(10,4),
  ADD COLUMN IF NOT EXISTS ofrece_retiro_tienda boolean DEFAULT false,
  ADD COLUMN IF NOT EXISTS ofrece_envio_domicilio boolean DEFAULT false,
  ADD COLUMN IF NOT EXISTS tipo_entrega_seleccionado public.tipo_entrega_oferta_enum,
  ADD COLUMN IF NOT EXISTS recargo_entrega_seleccionado numeric(10,4),
  ADD COLUMN IF NOT EXISTS tiempo_entrega_seleccionado_minutos integer,
  ADD COLUMN IF NOT EXISTS total_final numeric(10,4);

ALTER TABLE public.ofertas
  ALTER COLUMN tiempo_retiro_tienda_minutos SET NOT NULL,
  ALTER COLUMN ofrece_retiro_tienda SET NOT NULL,
  ALTER COLUMN ofrece_envio_domicilio SET NOT NULL,
  ALTER COLUMN tiempo_envio_domicilio_minutos DROP NOT NULL,
  ALTER COLUMN costo_envio_domicilio DROP NOT NULL;

UPDATE public.ofertas
SET tiempo_retiro_tienda_minutos = COALESCE(tiempo_retiro_tienda_minutos, 0);

UPDATE public.ofertas
SET ofrece_envio_domicilio = true
WHERE ofrece_envio_domicilio = false
  AND (
    tiempo_envio_domicilio_minutos IS NOT NULL
    OR costo_envio_domicilio IS NOT NULL
    OR tipo_entrega_seleccionado = 'ENVIO_DOMICILIO'
  );

UPDATE public.ofertas
SET ofrece_retiro_tienda = true
WHERE ofrece_retiro_tienda = false
  AND (
    tipo_entrega_seleccionado = 'RETIRO_TIENDA'
    OR ofrece_envio_domicilio = false
  );

UPDATE public.ofertas
SET tiempo_envio_domicilio_minutos = NULL,
    costo_envio_domicilio = NULL
WHERE ofrece_envio_domicilio = false;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_snapshot_completo'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_snapshot_completo;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_total_final_consistente'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_total_final_consistente;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_tiempo_retiro_nn'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_tiempo_retiro_nn;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_tiempo_envio_nn'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_tiempo_envio_nn;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_costo_envio_nn'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_costo_envio_nn;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_recargo_sel_nn'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_recargo_sel_nn;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_tiempo_sel_nn'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_tiempo_sel_nn;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_total_final_nn'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_total_final_nn;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_modalidad_disponible'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_modalidad_disponible;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_envio_config'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_envio_config;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_tipo_sel_disponible'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_tipo_sel_disponible;
  END IF;
END $$;

ALTER TABLE public.ofertas
  ADD CONSTRAINT chk_ofertas_tiempo_retiro_nn
    CHECK (tiempo_retiro_tienda_minutos >= 0),
  ADD CONSTRAINT chk_ofertas_tiempo_envio_nn
    CHECK (tiempo_envio_domicilio_minutos IS NULL OR tiempo_envio_domicilio_minutos >= 0),
  ADD CONSTRAINT chk_ofertas_costo_envio_nn
    CHECK (costo_envio_domicilio IS NULL OR costo_envio_domicilio >= 0),
  ADD CONSTRAINT chk_ofertas_recargo_sel_nn
    CHECK (recargo_entrega_seleccionado IS NULL OR recargo_entrega_seleccionado >= 0),
  ADD CONSTRAINT chk_ofertas_tiempo_sel_nn
    CHECK (tiempo_entrega_seleccionado_minutos IS NULL OR tiempo_entrega_seleccionado_minutos >= 0),
  ADD CONSTRAINT chk_ofertas_total_final_nn
    CHECK (total_final IS NULL OR total_final >= 0),
  ADD CONSTRAINT chk_ofertas_modalidad_disponible
    CHECK (ofrece_retiro_tienda OR ofrece_envio_domicilio),
  ADD CONSTRAINT chk_ofertas_envio_config
    CHECK (
      (NOT ofrece_envio_domicilio
       AND tiempo_envio_domicilio_minutos IS NULL
       AND costo_envio_domicilio IS NULL)
      OR
      (ofrece_envio_domicilio
       AND tiempo_envio_domicilio_minutos IS NOT NULL
       AND costo_envio_domicilio IS NOT NULL)
    ),
  ADD CONSTRAINT chk_ofertas_tipo_sel_disponible
    CHECK (
      tipo_entrega_seleccionado IS NULL
      OR (tipo_entrega_seleccionado = 'RETIRO_TIENDA' AND ofrece_retiro_tienda)
      OR (tipo_entrega_seleccionado = 'ENVIO_DOMICILIO' AND ofrece_envio_domicilio)
    ),
  ADD CONSTRAINT chk_ofertas_snapshot_completo
    CHECK (
      (tipo_entrega_seleccionado IS NULL
       AND recargo_entrega_seleccionado IS NULL
       AND tiempo_entrega_seleccionado_minutos IS NULL
       AND total_final IS NULL)
      OR
      (tipo_entrega_seleccionado = 'RETIRO_TIENDA'
       AND recargo_entrega_seleccionado IS NOT NULL
       AND tiempo_entrega_seleccionado_minutos IS NULL
       AND total_final IS NOT NULL)
      OR
      (tipo_entrega_seleccionado = 'ENVIO_DOMICILIO'
       AND recargo_entrega_seleccionado IS NOT NULL
       AND tiempo_entrega_seleccionado_minutos IS NOT NULL
       AND total_final IS NOT NULL)
    ),
  ADD CONSTRAINT chk_ofertas_total_final_consistente
    CHECK (
      total_final IS NULL
      OR recargo_entrega_seleccionado IS NULL
      OR total_final = total + recargo_entrega_seleccionado
    );

COMMENT ON COLUMN public.ofertas.total IS 'Subtotal/base de productos';
COMMENT ON COLUMN public.ofertas.ofrece_retiro_tienda IS 'Indica si la oferta permite retiro en tienda';
COMMENT ON COLUMN public.ofertas.ofrece_envio_domicilio IS 'Indica si la oferta permite envío a domicilio';
COMMENT ON COLUMN public.ofertas.tiempo_retiro_tienda_minutos IS 'Columna deprecada; se mantiene por compatibilidad y debe permanecer en 0';
COMMENT ON COLUMN public.ofertas.tiempo_envio_domicilio_minutos IS 'Tiempo estimado de entrega a domicilio en minutos';
COMMENT ON COLUMN public.ofertas.costo_envio_domicilio IS 'Recargo por envío a domicilio';
COMMENT ON COLUMN public.ofertas.tipo_entrega_seleccionado IS 'Modalidad elegida por el cliente al aceptar la oferta';
COMMENT ON COLUMN public.ofertas.total_final IS 'Monto final aceptado por el cliente según modalidad elegida';

COMMIT;
