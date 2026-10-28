BEGIN;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.calificaciones
    WHERE transaccion_id IS NOT NULL
    GROUP BY evaluador_id, transaccion_id
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Existen registros duplicados en calificaciones por (evaluador_id, transaccion_id). Limpia esos datos antes de crear el índice único.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.calificaciones_app
    WHERE transaccion_id IS NOT NULL
    GROUP BY usuario_id, transaccion_id
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Existen registros duplicados en calificaciones_app por (usuario_id, transaccion_id). Limpia esos datos antes de crear el índice único.';
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_calificaciones_transaccion_id
  ON public.calificaciones (transaccion_id);

CREATE UNIQUE INDEX IF NOT EXISTS uq_calificaciones_evaluador_transaccion
  ON public.calificaciones (evaluador_id, transaccion_id);

CREATE INDEX IF NOT EXISTS idx_calificaciones_app_transaccion_id
  ON public.calificaciones_app (transaccion_id);

CREATE UNIQUE INDEX IF NOT EXISTS uq_calificaciones_app_usuario_transaccion
  ON public.calificaciones_app (usuario_id, transaccion_id)
  WHERE transaccion_id IS NOT NULL;

COMMIT;
