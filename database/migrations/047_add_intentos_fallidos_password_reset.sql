-- =============================================================================
-- MIGRACION 047 - CONTADOR DE INTENTOS FALLIDOS EN PASSWORD_RESETS
-- =============================================================================
-- El código de verificación de reset es de 6 dígitos y vive hasta 60 minutos
-- (RESET_TOKEN_EXPIRE_MINUTES) sin ningún límite de intentos, lo que lo hacía
-- adivinable por fuerza bruta (~1M combinaciones) contra /auth/verify-reset-code
-- y /auth/reset-password. Este contador permite bloquear el token tras varios
-- intentos fallidos, obligando a solicitar un código nuevo.
-- =============================================================================

ALTER TABLE password_resets
    ADD COLUMN IF NOT EXISTS intentos_fallidos INTEGER NOT NULL DEFAULT 0;
