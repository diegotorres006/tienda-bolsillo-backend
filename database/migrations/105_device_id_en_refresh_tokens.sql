-- ============================================================
-- MIGRACIÓN 105 - device_id en refresh_tokens (tope de 3 dispositivos)
-- ============================================================
-- Habilita hasta 3 sesiones simultáneas por cuenta (cliente o proveedor).
-- Hasta ahora `cuenta_concurrente` era binario: una sola sesión, o
-- infinitas. Para poner un tope real hace falta saber CUÁNTAS sesiones
-- (dispositivos) tiene vivas un usuario, así que cada refresh token queda
-- etiquetado con el device_id que lo generó (el mismo UUID que ya usa el
-- cliente para FCM, ver `dispositivos`/`SecureStorageDeviceIdProvider`).
--
-- Nullable a propósito: los refresh tokens ya emitidos (sin device_id) y
-- los del login origen="pago_web" (checkout web, sin device_id porque no
-- es la app) no participan del tope de 3 -- se ignoran al contar/evictar.
--
-- Sin FK a `dispositivos.device_id`: el login puede ocurrir antes de que
-- el cliente registre el device_id para FCM (dispositivos aún no tiene
-- esa fila), y no queremos que el login falle por eso.
--
-- Es re-ejecutable: usa IF NOT EXISTS.
-- ============================================================

BEGIN;

ALTER TABLE refresh_tokens
    ADD COLUMN IF NOT EXISTS device_id UUID NULL;

CREATE INDEX IF NOT EXISTS idx_refresh_tokens_usuario_device
    ON refresh_tokens (usuario_id, device_id)
    WHERE revoked_at IS NULL;

COMMENT ON COLUMN refresh_tokens.device_id IS
    'device_id (UUID) del dispositivo que generó este refresh token. NULL en tokens pre-migración o en login origen=pago_web. Usado para el tope de 3 sesiones concurrentes por cuenta.';

COMMIT;
