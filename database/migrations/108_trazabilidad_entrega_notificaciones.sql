-- ============================================================
-- MIGRACIÓN 108 - Trazabilidad de entrega de notificaciones push (diagnóstico)
-- ============================================================
-- Instrumentación TEMPORAL para localizar en qué tramo del pipeline
-- (backend -> FCM -> dispositivo -> banner) ocurre el delay reportado en
-- notificaciones push (ver investigación de delay de notificaciones,
-- sección "8. Diagnóstico basado en timestamps").
--
-- Una fila por (mensaje, dispositivo) enviado desde
-- NotificationService.send_to_users. El backend llena las columnas
-- *_backend*/fcm_* al enviar; el cliente Flutter completa el resto vía
-- PATCH /fcm/delivery-trace, correlacionado por fcm_message_id (el mismo
-- id que FCM entrega como RemoteMessage.messageId).
--
-- No es una tabla operativa del producto: se puede eliminar (DROP TABLE)
-- una vez confirmada la causa raíz del delay.
--
-- Es re-ejecutable: usa IF NOT EXISTS.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS notificacion_delivery_trace (
    id BIGSERIAL PRIMARY KEY,

    -- Correlación con el cliente (RemoteMessage.messageId en Flutter).
    -- Nulo cuando el envío a FCM falló antes de obtener respuesta.
    fcm_message_id VARCHAR(255),

    usuario_id INTEGER REFERENCES usuarios(id) ON DELETE SET NULL,
    device_id UUID REFERENCES dispositivos(device_id) ON DELETE SET NULL,
    notif_type VARCHAR(50) NOT NULL DEFAULT '',

    -- Tramo backend -> FCM
    created_at_backend TIMESTAMP NOT NULL,
    sent_to_fcm_at TIMESTAMP NOT NULL,
    fcm_response_at TIMESTAMP,
    fcm_success BOOLEAN,
    fcm_error TEXT,

    -- Tramo FCM -> dispositivo -> banner (reportado por el cliente)
    received_by_flutter_at TIMESTAMP,
    local_notification_show_called_at TIMESTAMP,
    app_state VARCHAR(20),
    battery_optimization_exempt BOOLEAN,
    client_os_version VARCHAR(100),
    client_reported_at TIMESTAMP,

    created_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_notificacion_delivery_trace_fcm_message_id
    ON notificacion_delivery_trace (fcm_message_id);

CREATE INDEX IF NOT EXISTS ix_notificacion_delivery_trace_usuario_created
    ON notificacion_delivery_trace (usuario_id, created_at_backend);

COMMENT ON TABLE notificacion_delivery_trace IS
    'Instrumentación TEMPORAL de diagnóstico: timestamps de cada tramo del pipeline de push (backend -> FCM -> dispositivo -> banner), correlacionados por fcm_message_id. Ver investigación de delay de notificaciones. Eliminable una vez confirmada la causa raíz.';

COMMIT;
