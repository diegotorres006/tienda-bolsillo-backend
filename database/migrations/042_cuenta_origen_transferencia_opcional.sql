-- =============================================================================
-- MIGRACIÓN 042 - CUENTA ORIGEN DE TRANSFERENCIA OPCIONAL
-- =============================================================================
-- El cliente no tiene un flujo para registrar una cuenta bancaria propia:
-- solo adjunta la foto del comprobante de la transferencia que ya realizó
-- por fuera de la app. cuenta_origen_id queda como referencia opcional
-- (se completa solo si en el futuro se captura la cuenta del cliente),
-- pero cuenta_destino_id (la cuenta del proveedor que recibió el pago)
-- sigue siendo obligatoria.
-- =============================================================================

ALTER TABLE public.transferencias
    ALTER COLUMN cuenta_origen_id DROP NOT NULL;
