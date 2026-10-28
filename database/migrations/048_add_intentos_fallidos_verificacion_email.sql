-- =============================================================================
-- MIGRACION 048 - CONTADOR DE INTENTOS FALLIDOS EN VERIFICACION DE EMAIL
-- =============================================================================
-- Los codigos de verificacion de email (registro nuevo via email_pre_verification
-- y el flujo legacy en usuarios.email_verification_code) son de 6 caracteres
-- hexadecimales (secrets.token_hex(3), ~16.7M combinaciones) y viven varias horas
-- (verification_code_expiration_hours) sin ningun rate limiting en los endpoints,
-- el mismo patron de fuerza bruta ya corregido para el reset de password
-- (migracion 047). Sin este contador, alguien podia intentar adivinar el codigo
-- de verificacion de un email ajeno para completar un registro o "verificar"
-- una cuenta que no le pertenece.
-- =============================================================================

ALTER TABLE email_pre_verification
    ADD COLUMN IF NOT EXISTS intentos_fallidos INTEGER NOT NULL DEFAULT 0;

ALTER TABLE usuarios
    ADD COLUMN IF NOT EXISTS intentos_verificacion_email INTEGER NOT NULL DEFAULT 0;
