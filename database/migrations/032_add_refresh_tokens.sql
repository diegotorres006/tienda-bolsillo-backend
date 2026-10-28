-- Migration: 031_add_refresh_tokens.sql
-- Agrega tabla para gestión de refresh tokens con soporte de revocación.
-- El token en sí viaja como JWT; aquí se guarda el hash SHA-256 para poder revocarlo.

CREATE TABLE refresh_tokens (
    id          SERIAL PRIMARY KEY,
    usuario_id  INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    token_hash  VARCHAR(64) NOT NULL UNIQUE,           -- SHA-256 del refresh token JWT
    expires_at  TIMESTAMP WITH TIME ZONE NOT NULL,
    revoked_at  TIMESTAMP WITH TIME ZONE NULL,         -- NULL = activo
    created_at  TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_refresh_tokens_usuario_id ON refresh_tokens(usuario_id);
CREATE INDEX idx_refresh_tokens_token_hash  ON refresh_tokens(token_hash);
-- Índice parcial para consultas de tokens activos (no revocados y no expirados)
CREATE INDEX idx_refresh_tokens_activos
    ON refresh_tokens(usuario_id, expires_at)
    WHERE revoked_at IS NULL;
