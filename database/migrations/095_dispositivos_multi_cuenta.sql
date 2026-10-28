-- ============================================================
-- MIGRACIÓN 095 - Dispositivos FCM compartidos entre varias cuentas
-- ============================================================
-- Hasta ahora `fcm_token` era UNIQUE global: un dispositivo físico solo
-- podía estar vinculado a UNA cuenta a la vez. Al usar el selector
-- "Cambiar de cuenta" el backend borraba silenciosamente la fila de la
-- cuenta anterior para reasignar el token a la nueva, dejándola sin
-- ningún dispositivo registrado (y por lo tanto, sin poder recibir
-- llamadas) sin aviso alguno.
--
-- Se reemplaza por UNIQUE(usuario_id, fcm_token): el mismo token puede
-- asociarse a varias cuentas guardadas en el mismo dispositivo.
--
-- Es re-ejecutable: usa IF EXISTS / IF NOT EXISTS.
-- ============================================================

BEGIN;

DROP INDEX IF EXISTS uq_dispositivos_fcm_token;

CREATE UNIQUE INDEX IF NOT EXISTS uq_dispositivos_usuario_fcm_token
    ON dispositivos_usuario (usuario_id, fcm_token);

COMMENT ON INDEX uq_dispositivos_usuario_fcm_token IS
    'Un mismo token FCM (dispositivo físico) puede registrarse para varias cuentas a la vez; ya no puede repetirse fila para la misma cuenta.';

COMMIT;
