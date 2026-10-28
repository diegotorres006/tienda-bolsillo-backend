-- Migration: 024_add_email_verification_fields.sql
-- Adds fields for email verification during user registration

ALTER TABLE usuarios
ADD COLUMN email_verification_code VARCHAR(6),
ADD COLUMN code_expires_at TIMESTAMP,
ADD COLUMN email_verified BOOLEAN DEFAULT FALSE;

-- Indices para optimizar consultas de verificación de email
CREATE INDEX idx_usuarios_email_verification_code ON usuarios(email_verification_code);
CREATE INDEX idx_usuarios_email_verified ON usuarios(email_verified);