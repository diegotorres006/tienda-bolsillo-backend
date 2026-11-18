BEGIN;

CREATE TABLE IF NOT EXISTS pagos_deuna (
    referencia VARCHAR(100) PRIMARY KEY,
    historial_id INTEGER NOT NULL UNIQUE REFERENCES historial_pagos(id),
    suscripcion_id INTEGER NOT NULL REFERENCES suscripciones(id),
    provider_reference VARCHAR(128) UNIQUE,
    provider_status VARCHAR(64),
    expires_at TIMESTAMPTZ,
    notified_at TIMESTAMPTZ,
    next_check_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    estado VARCHAR(16) NOT NULL CHECK (
        estado IN ('CREATING', 'UNKNOWN', 'PENDING', 'APPROVED', 'REJECTED', 'CANCELLED', 'EXPIRED')
    )
);

CREATE TABLE IF NOT EXISTS solicitudes_pago_deuna (
    checkout_key UUID PRIMARY KEY,
    referencia VARCHAR(100) NOT NULL REFERENCES pagos_deuna(referencia)
);

CREATE TABLE IF NOT EXISTS eventos_pago_deuna (
    id BIGSERIAL PRIMARY KEY,
    referencia VARCHAR(100) REFERENCES pagos_deuna(referencia),
    event_key VARCHAR(128) NOT NULL UNIQUE,
    origen VARCHAR(16) NOT NULL CHECK (origen IN ('CHECKOUT', 'VERIFY', 'WEBHOOK', 'WORKER')),
    estado VARCHAR(16),
    provider_status VARCHAR(64),
    payload_sha256 CHAR(64) NOT NULL,
    firma_verificada BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Conservar intentos DEUNA anteriores. Los pagos CHAS/tarjeta también usan
-- historial_pagos, por eso se excluyen por su relación especializada.
INSERT INTO pagos_deuna (
    referencia, historial_id, suscripcion_id, provider_status, next_check_at, estado
)
SELECT
    h.transaccion_id_deuna, h.id, h.suscripcion_id, h.estado_pago,
    CURRENT_TIMESTAMP,
    CASE UPPER(h.estado_pago)
        WHEN 'APPROVED' THEN 'APPROVED'
        WHEN 'REJECTED' THEN 'REJECTED'
        WHEN 'EXPIRED' THEN 'EXPIRED'
        WHEN 'CANCELLED' THEN 'CANCELLED'
        WHEN 'CANCELED' THEN 'CANCELLED'
        WHEN 'REVERSED' THEN 'CANCELLED'
        WHEN 'REFUNDED' THEN 'CANCELLED'
        WHEN 'PENDING' THEN 'PENDING'
        WHEN 'CREATING' THEN 'UNKNOWN'
        ELSE 'UNKNOWN'
    END
FROM historial_pagos h
LEFT JOIN pagos_chas c ON c.historial_id = h.id
LEFT JOIN pagos_tarjeta t ON t.historial_id = h.id
WHERE h.transaccion_id_deuna IS NOT NULL
  AND c.historial_id IS NULL
  AND t.historial_id IS NULL
ON CONFLICT DO NOTHING;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pagos_deuna
        WHERE estado IN ('CREATING', 'UNKNOWN', 'PENDING')
        GROUP BY suscripcion_id HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION 'Migracion 124: hay varios pagos DEUNA abiertos para una suscripcion; conciliarlos antes de continuar';
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_pagos_deuna_abiertos
    ON pagos_deuna(suscripcion_id)
    WHERE estado IN ('CREATING', 'UNKNOWN', 'PENDING');
CREATE INDEX IF NOT EXISTS ix_pagos_deuna_pendientes
    ON pagos_deuna(next_check_at)
    WHERE estado IN ('UNKNOWN', 'PENDING');

COMMIT;
