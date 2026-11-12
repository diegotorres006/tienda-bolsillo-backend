-- ============================================================
-- MIGRACIÓN 119 - Contacto web, CRM real, delivery_status OTP y catálogo (DEF-03/10/11)
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS mensajes_contacto (
    id SERIAL PRIMARY KEY,
    request_id VARCHAR(64) UNIQUE,
    asunto VARCHAR(150) NOT NULL,
    nombre_negocio VARCHAR(150) NOT NULL,
    nombre_completo VARCHAR(150) NOT NULL,
    email VARCHAR(254) NOT NULL,
    telefono VARCHAR(30) NOT NULL,
    ip_address VARCHAR(45),
    email_enviado BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS crm_solicitud_seguimiento (
    id SERIAL PRIMARY KEY,
    solicitud_id INTEGER NOT NULL UNIQUE REFERENCES solicitudes_actualizacion_identidad(id) ON DELETE CASCADE,
    crm_estado VARCHAR(40) NOT NULL DEFAULT 'RECIBIDA',
    campos_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    historial_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    revisado_por_usuario_id INTEGER REFERENCES usuarios(id),
    validado_por_usuario_id INTEGER REFERENCES usuarios(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE business_email_verifications
    ADD COLUMN IF NOT EXISTS delivery_status VARCHAR(20) NOT NULL DEFAULT 'pending',
    ADD COLUMN IF NOT EXISTS delivery_error TEXT NULL;

UPDATE categorias
SET nombre = 'Boutique e Implementos Deportivos'
WHERE id = 7 AND nombre ILIKE 'Booutique%';

COMMIT;
