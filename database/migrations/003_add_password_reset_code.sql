-- =========================================
-- MIGRATION: Password Reset Code
-- =========================================
-- =========================
--  PASSWORD_RESET -> AGREGAR CAMPO CODE
-- =========================
-- Agregar columna para almacenar el código de 6 dígitos
ALTER TABLE "password_reset"
ADD COLUMN IF NOT EXISTS "code" VARCHAR(6);

COMMENT ON COLUMN "password_reset"."code" IS 'Código de 6 dígitos enviado al email del usuario para validar el reset de contraseña';