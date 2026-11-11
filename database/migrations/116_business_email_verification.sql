-- ============================================================
-- MIGRACION 116 - Pre-verificacion temprana de correo de negocio
-- ============================================================
-- Soporta el flujo web de validacion temprana de correo electronico
-- antes del wizard de 4 pasos de Mi Negocio sin crear usuarios ni
-- sesiones prematuras y sin guardar codigos ni tokens en texto plano.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS business_email_verifications (
    id SERIAL PRIMARY KEY,
    email VARCHAR(100) UNIQUE NOT NULL,
    challenge_hash VARCHAR(64) NOT NULL,
    code_hmac VARCHAR(64) NOT NULL,
    code_expires_at TIMESTAMP NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    telefono VARCHAR(20) NOT NULL,
    acepta_terminos BOOLEAN NOT NULL DEFAULT TRUE,
    acepta_uso_datos BOOLEAN NOT NULL DEFAULT TRUE,
    intentos_fallidos INTEGER NOT NULL DEFAULT 0,
    last_sent_at TIMESTAMP NOT NULL,
    verified_at TIMESTAMP NULL,
    proof_hash VARCHAR(64) NULL,
    proof_expires_at TIMESTAMP NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_business_email_verifications_proof_hash
    ON business_email_verifications(proof_hash);

COMMIT;
