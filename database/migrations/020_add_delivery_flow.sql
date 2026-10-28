BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_type WHERE typname = 'estado_entrega_enum'
  ) THEN
    CREATE TYPE public.estado_entrega_enum AS ENUM (
      'PENDIENTE_PREPARACION',
      'EN_PREPARACION',
      'LISTO_PARA_RETIRO',
      'EN_CAMINO',
      'INCIDENCIA',
      'COMPLETADA',
      'CANCELADA'
    );
  END IF;
END $$;

ALTER TABLE public.entregas
  ADD COLUMN IF NOT EXISTS transaccion_id integer,
  ADD COLUMN IF NOT EXISTS codigo_confirmacion character varying(20),
  ADD COLUMN IF NOT EXISTS fecha_lista timestamp without time zone,
  ADD COLUMN IF NOT EXISTS observaciones text;

ALTER TABLE public.entregas
  ALTER COLUMN fecha_despacho TYPE timestamp without time zone
    USING CASE
      WHEN fecha_despacho IS NULL THEN NULL
      ELSE fecha_despacho::timestamp
    END,
  ALTER COLUMN fecha_entrega TYPE timestamp without time zone
    USING CASE
      WHEN fecha_entrega IS NULL THEN NULL
      ELSE fecha_entrega::timestamp
    END;

ALTER TABLE public.entregas
  ALTER COLUMN estado_entrega TYPE public.estado_entrega_enum
  USING (
    CASE COALESCE(estado_entrega::text, 'PENDIENTE')
      WHEN 'ACTIVO' THEN 'PENDIENTE_PREPARACION'
      WHEN 'PENDIENTE' THEN 'PENDIENTE_PREPARACION'
      WHEN 'ACEPTADA' THEN 'EN_PREPARACION'
      WHEN 'VERIFICADO' THEN 'COMPLETADA'
      WHEN 'INACTIVO' THEN 'CANCELADA'
      WHEN 'BLOQUEADO' THEN 'INCIDENCIA'
      WHEN 'CERRADO' THEN 'COMPLETADA'
      ELSE 'PENDIENTE_PREPARACION'
    END
  )::public.estado_entrega_enum;

UPDATE public.entregas
SET estado_entrega = 'PENDIENTE_PREPARACION'
WHERE estado_entrega IS NULL;

ALTER TABLE public.entregas
  ALTER COLUMN estado_entrega SET DEFAULT 'PENDIENTE_PREPARACION'::public.estado_entrega_enum,
  ALTER COLUMN estado_entrega SET NOT NULL,
  ALTER COLUMN metodo_entrega SET DEFAULT 'EN_LOCAL'::public.tipo_entrega_enum;

CREATE UNIQUE INDEX IF NOT EXISTS ux_entregas_transaccion_id
  ON public.entregas (transaccion_id)
  WHERE transaccion_id IS NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'entregas_transaccion_id_fkey'
  ) THEN
    ALTER TABLE public.entregas
      ADD CONSTRAINT entregas_transaccion_id_fkey
      FOREIGN KEY (transaccion_id)
      REFERENCES public.transacciones(id);
  END IF;
END $$;

COMMIT;
