-- Migration: 025_add_email_pre_verification.sql
-- Adds table for temporary email verification before user registration

CREATE TABLE email_pre_verification (
    id SERIAL PRIMARY KEY,
    email VARCHAR(100) UNIQUE NOT NULL,
    verification_code VARCHAR(6) NOT NULL,
    code_expires_at TIMESTAMP NOT NULL,
    user_data JSONB NOT NULL,  -- Store registration data temporarily
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- indices para optimizar consultas por email y código de verificación
CREATE INDEX idx_email_pre_verification_email ON email_pre_verification(email);
CREATE INDEX idx_email_pre_verification_code ON email_pre_verification(verification_code);