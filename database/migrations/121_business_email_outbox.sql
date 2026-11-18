BEGIN;
CREATE TABLE IF NOT EXISTS business_email_outbox (
 id BIGSERIAL PRIMARY KEY,
 event_key VARCHAR(64) NOT NULL UNIQUE,
 usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
 recipient VARCHAR(100) NOT NULL,
 event VARCHAR(40) NOT NULL,
 solicitud_id INTEGER REFERENCES solicitudes_actualizacion_identidad(id) ON DELETE SET NULL,
 revision VARCHAR(100) NOT NULL,
 details JSONB NOT NULL DEFAULT '[]',
 status VARCHAR(20) NOT NULL DEFAULT 'pending'
   CHECK (status IN ('pending','sending','sent','failed','uncertain')),
 attempts JSONB NOT NULL DEFAULT '[]',
 next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
 provider_id VARCHAR(200),
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_business_email_outbox_pending
 ON business_email_outbox(status,next_attempt_at);
CREATE INDEX IF NOT EXISTS idx_business_email_outbox_user
 ON business_email_outbox(usuario_id,id);
CREATE TABLE IF NOT EXISTS identity_document_revisions (
 id BIGSERIAL PRIMARY KEY,
 solicitud_id INTEGER NOT NULL REFERENCES solicitudes_actualizacion_identidad(id) ON DELETE CASCADE,
 documento_id INTEGER NOT NULL REFERENCES documentos(id) ON DELETE CASCADE,
 author_usuario_id INTEGER REFERENCES usuarios(id) ON DELETE SET NULL,
 revision TIMESTAMP NOT NULL,
 filename VARCHAR(100) NOT NULL,
 mime_type VARCHAR(100) NOT NULL,
 content BYTEA NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE(documento_id,revision)
);
CREATE INDEX IF NOT EXISTS idx_identity_document_revisions_request ON identity_document_revisions(solicitud_id);
COMMIT;
