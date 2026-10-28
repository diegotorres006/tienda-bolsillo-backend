BEGIN;

-- ============================================================================
-- Migration 026: Sistema de recordatorios logísticos (cliente/proveedor)
-- - Compatibiliza columnas de recordatorio ya presentes en producción.
-- - Agrega preferencias por usuario para activar/desactivar recordatorios.
-- - Crea historial de envíos para auditoría y control de duplicidad por ventana.
-- ============================================================================

-- --------------------------------------------------------------------------
-- 1) Compatibilidad de columnas de recordatorio en entregas
-- --------------------------------------------------------------------------
ALTER TABLE public.entregas
  ADD COLUMN IF NOT EXISTS recordatorio_enviado boolean DEFAULT false,
  ADD COLUMN IF NOT EXISTS fecha_recordatorio_enviado timestamp without time zone,
  ADD COLUMN IF NOT EXISTS recordatorio_proveedor_enviado boolean DEFAULT false,
  ADD COLUMN IF NOT EXISTS fecha_recordatorio_proveedor_enviado timestamp without time zone,
  ADD COLUMN IF NOT EXISTS fecha_inicio_preparacion timestamp without time zone;

UPDATE public.entregas
SET recordatorio_proveedor_enviado = false
WHERE recordatorio_proveedor_enviado IS NULL;

ALTER TABLE public.entregas
  ALTER COLUMN recordatorio_proveedor_enviado SET NOT NULL;

COMMENT ON COLUMN public.entregas.recordatorio_enviado IS
  'Indica si ya se envió al menos un recordatorio de confirmación al cliente';

COMMENT ON COLUMN public.entregas.fecha_recordatorio_enviado IS
  'Fecha/hora del último recordatorio de confirmación enviado al cliente';

COMMENT ON COLUMN public.entregas.recordatorio_proveedor_enviado IS
  'Indica si ya se envió al menos un recordatorio de preparación/despacho al proveedor';

COMMENT ON COLUMN public.entregas.fecha_recordatorio_proveedor_enviado IS
  'Fecha/hora del último recordatorio de preparación/despacho enviado al proveedor';

COMMENT ON COLUMN public.entregas.fecha_inicio_preparacion IS
  'Fecha/hora en la que la entrega ingresó al estado EN_PREPARACION';

-- --------------------------------------------------------------------------
-- 2) Preferencias de recordatorios por usuario (opt-out)
-- --------------------------------------------------------------------------
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS recordatorios_cliente_activos boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS recordatorios_proveedor_activos boolean NOT NULL DEFAULT true;

COMMENT ON COLUMN public.usuarios.recordatorios_cliente_activos IS
  'Permite activar/desactivar recordatorios de confirmación para rol cliente';

COMMENT ON COLUMN public.usuarios.recordatorios_proveedor_activos IS
  'Permite activar/desactivar recordatorios de preparación/despacho para rol proveedor';

-- --------------------------------------------------------------------------
-- 3) Historial/Auditoría de recordatorios enviados
-- --------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.recordatorios_entrega (
  id                SERIAL PRIMARY KEY,
  entrega_id         INTEGER      NOT NULL REFERENCES public.entregas(id) ON DELETE CASCADE,
  transaccion_id     INTEGER      REFERENCES public.transacciones(id) ON DELETE SET NULL,
  usuario_id         INTEGER      NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  destinatario       VARCHAR(20)  NOT NULL CHECK (destinatario IN ('CLIENTE', 'PROVEEDOR')),
  tipo_recordatorio  VARCHAR(80)  NOT NULL,
  metodo_entrega     VARCHAR(30),
  estado_entrega     VARCHAR(40),
  ventana_inicio     TIMESTAMP    NOT NULL,
  ventana_fin        TIMESTAMP,
  title              VARCHAR(255) NOT NULL,
  body               TEXT         NOT NULL,
  payload            JSONB,
  canal              VARCHAR(20)  NOT NULL DEFAULT 'FCM',
  enviado_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
  created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uidx_recordatorios_entrega_window
  ON public.recordatorios_entrega (
    entrega_id,
    destinatario,
    tipo_recordatorio,
    ventana_inicio
  );

CREATE INDEX IF NOT EXISTS idx_recordatorios_entrega_entrega_id
  ON public.recordatorios_entrega (entrega_id);

CREATE INDEX IF NOT EXISTS idx_recordatorios_entrega_usuario_id
  ON public.recordatorios_entrega (usuario_id);

CREATE INDEX IF NOT EXISTS idx_recordatorios_entrega_enviado_at
  ON public.recordatorios_entrega (enviado_at DESC);

COMMIT;
