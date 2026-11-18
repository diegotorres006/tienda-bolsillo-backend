BEGIN;
ALTER TABLE business_email_outbox
 ADD COLUMN IF NOT EXISTS suscripcion_id INTEGER REFERENCES suscripciones(id) ON DELETE SET NULL,
 ADD COLUMN IF NOT EXISTS local_id INTEGER REFERENCES locales_proveedor(id) ON DELETE SET NULL,
 ADD COLUMN IF NOT EXISTS fecha_vencimiento TIMESTAMP,
 ADD COLUMN IF NOT EXISTS umbral INTEGER,
 ADD COLUMN IF NOT EXISTS periodo VARCHAR(10);
CREATE UNIQUE INDEX IF NOT EXISTS idx_subscription_email_reminder_unique
 ON business_email_outbox(suscripcion_id,local_id,fecha_vencimiento,umbral)
 WHERE suscripcion_id IS NOT NULL;
COMMIT;
