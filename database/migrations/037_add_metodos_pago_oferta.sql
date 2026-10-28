BEGIN;

ALTER TABLE public.ofertas
  ADD COLUMN IF NOT EXISTS acepta_pago_local boolean DEFAULT false,
  ADD COLUMN IF NOT EXISTS acepta_transferencia boolean DEFAULT true;

UPDATE public.ofertas
SET acepta_pago_local = COALESCE(acepta_pago_local, false),
    acepta_transferencia = COALESCE(acepta_transferencia, true);

ALTER TABLE public.ofertas
  ALTER COLUMN acepta_pago_local SET NOT NULL,
  ALTER COLUMN acepta_transferencia SET NOT NULL;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_metodo_pago_presente'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_metodo_pago_presente;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_ofertas_pago_local_solo_retiro'
  ) THEN
    ALTER TABLE public.ofertas
      DROP CONSTRAINT chk_ofertas_pago_local_solo_retiro;
  END IF;
END $$;

ALTER TABLE public.ofertas
  ADD CONSTRAINT chk_ofertas_metodo_pago_presente
    CHECK (acepta_pago_local OR acepta_transferencia),
  ADD CONSTRAINT chk_ofertas_pago_local_solo_retiro
    CHECK (
      NOT (acepta_pago_local AND NOT acepta_transferencia AND ofrece_envio_domicilio)
    );

COMMENT ON COLUMN public.ofertas.acepta_pago_local IS 'Indica si el proveedor acepta que el cliente pague en el local al retirar el pedido';
COMMENT ON COLUMN public.ofertas.acepta_transferencia IS 'Indica si el proveedor acepta pago por transferencia bancaria (con comprobante subido por el cliente)';

COMMIT;
