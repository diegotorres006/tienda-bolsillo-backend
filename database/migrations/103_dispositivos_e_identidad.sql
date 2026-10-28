-- ============================================================
-- MIGRACIÓN 103 - Identidad de dispositivo separada del token FCM
-- ============================================================
-- dispositivos_usuario mezcla dos conceptos en una sola fila: "el
-- dispositivo físico" y "el token FCM actual". Eso trae dos problemas:
--
--   1. Cuando el token rota no hay continuidad de identidad del
--      dispositivo -- la fila vieja queda huérfana y se crea una nueva.
--   2. No existe una noción explícita de "esta cuenta está activa ahora
--      mismo en este dispositivo": el envío de push simplemente manda a
--      TODAS las filas de un usuario, incluidas cuentas que ya cerraron
--      sesión o cambiaron de cuenta en ese dispositivo pero cuyo token
--      nunca se desvinculó ahí (ver selector "cambiar de cuenta"). Eso
--      permite que dos cuentas que compartieron un dispositivo reciban
--      notificaciones que no les corresponden (ofertas, chat, pagos --
--      no solo llamadas, que sí filtran por cuenta activa del lado del
--      cliente).
--
-- Esta migración introduce:
--   - `dispositivos`: una fila por instalación física, con un device_id
--     estable (independiente del token). `fcm_token_actual` se actualiza
--     in-place cuando el token rota.
--   - `cuenta_dispositivo`: tabla puente (usuario_id, device_id, activo)
--     que reemplaza la inferencia implícita de "cuenta activa en este
--     dispositivo" por un dato explícito y consultable. El envío de push
--     deberá filtrar por activo = true (esto se hace en un cambio de
--     código aparte, no en esta migración).
--
-- `dispositivos_usuario` NO se toca ni se elimina todavía: sigue siendo
-- la fuente que usa el envío de push actual hasta que ese código migre a
-- las tablas nuevas. Esta migración solo agrega y hace backfill.
--
-- El backfill genera un device_id nuevo (aleatorio) por cada token FCM
-- distinto que ya existía -- es un device_id "provisional": el cliente
-- todavía no genera ni envía su propio UUID de instalación, así que estos
-- dispositivos migrados no tienen (todavía) continuidad real con una
-- instalación física conocida por el cliente. Eso llega en un cambio
-- posterior de esta misma iniciativa, cuando el cliente empiece a mandar
-- su propio device_id en el registro/renovación de token.
--
-- Es re-ejecutable: CREATE TABLE IF NOT EXISTS + backfill con
-- ON CONFLICT DO NOTHING sobre las constraints UNIQUE de cada tabla.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS dispositivos (
    device_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    plataforma VARCHAR(20) NOT NULL,
    fcm_token_actual VARCHAR(512) UNIQUE,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now()
);

COMMENT ON TABLE dispositivos IS
    'Instalación física de la app, identificada por un device_id estable generado por el cliente -- independiente del token FCM, que puede rotar (fcm_token_actual se actualiza in-place) sin perder la identidad del dispositivo.';

CREATE TABLE IF NOT EXISTS cuenta_dispositivo (
    id SERIAL PRIMARY KEY,
    usuario_id INTEGER NOT NULL REFERENCES usuarios (id) ON DELETE CASCADE,
    device_id UUID NOT NULL REFERENCES dispositivos (device_id) ON DELETE CASCADE,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now(),
    CONSTRAINT uq_cuenta_dispositivo UNIQUE (usuario_id, device_id)
);

CREATE INDEX IF NOT EXISTS idx_cuenta_dispositivo_usuario_activo
    ON cuenta_dispositivo (usuario_id, activo);

COMMENT ON TABLE cuenta_dispositivo IS
    'Asociación activa/inactiva entre una cuenta y un dispositivo -- fuente de verdad de "qué cuenta está en sesión ahora mismo en este dispositivo". El envío de push debe filtrar por activo = true para no mezclar notificaciones entre cuentas que comparten el mismo dispositivo físico.';

-- Backfill: un `dispositivos` por cada token físico distinto que ya
-- existía en dispositivos_usuario (se toma la plataforma de su fila más
-- reciente como representativa).
INSERT INTO dispositivos (device_id, plataforma, fcm_token_actual, created_at, updated_at)
SELECT gen_random_uuid(), legacy.plataforma, legacy.fcm_token, legacy.created_at, legacy.updated_at
FROM (
    SELECT DISTINCT ON (fcm_token)
        fcm_token, plataforma, created_at, updated_at
    FROM dispositivos_usuario
    ORDER BY fcm_token, updated_at DESC
) legacy
ON CONFLICT (fcm_token_actual) DO NOTHING;

-- Backfill: una `cuenta_dispositivo` activa por cada asociación
-- usuario<->token que ya existía en dispositivos_usuario.
INSERT INTO cuenta_dispositivo (usuario_id, device_id, activo, created_at, updated_at)
SELECT d.usuario_id, disp.device_id, true, d.created_at, d.updated_at
FROM dispositivos_usuario d
JOIN dispositivos disp ON disp.fcm_token_actual = d.fcm_token
ON CONFLICT (usuario_id, device_id) DO NOTHING;

COMMIT;
