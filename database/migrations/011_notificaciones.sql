-- Migration 011: Tabla de notificaciones persistentes
-- Cada notificación está asociada a un usuario destinatario.
-- Incluye target_route para navegación interna en la app.

CREATE TABLE IF NOT EXISTS notificaciones (
    id           SERIAL PRIMARY KEY,
    usuario_id   INTEGER      NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    title        VARCHAR(255) NOT NULL,
    body         TEXT         NOT NULL,
    type         VARCHAR(50)  NOT NULL DEFAULT 'GENERAL',
    data         JSONB,
    target_route VARCHAR(500),
    is_read      BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_notificaciones_usuario_id
    ON notificaciones(usuario_id);

CREATE INDEX IF NOT EXISTS idx_notificaciones_usuario_unread
    ON notificaciones(usuario_id, is_read)
    WHERE is_read = FALSE;
