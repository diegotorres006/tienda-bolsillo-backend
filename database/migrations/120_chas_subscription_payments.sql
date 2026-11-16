BEGIN;
CREATE TABLE IF NOT EXISTS pagos_chas (
    referencia UUID PRIMARY KEY,
    notified_at TIMESTAMPTZ,
    historial_id INTEGER NOT NULL UNIQUE REFERENCES historial_pagos(id),
    suscripcion_id INTEGER NOT NULL REFERENCES suscripciones(id),
    order_id VARCHAR(128) UNIQUE,
    qr_base64 TEXT,
    expires_at TIMESTAMPTZ,
    next_check_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    estado VARCHAR(16) NOT NULL CHECK (
        estado IN ('CREATING', 'UNKNOWN', 'PENDING', 'APPROVED', 'REJECTED', 'REFUNDED')
    )
);
CREATE TABLE IF NOT EXISTS solicitudes_pago_chas (
    checkout_key UUID PRIMARY KEY,
    referencia UUID NOT NULL REFERENCES pagos_chas(referencia)
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_pagos_chas_abiertos
    ON pagos_chas(suscripcion_id) WHERE estado IN ('CREATING', 'UNKNOWN', 'PENDING');
CREATE INDEX IF NOT EXISTS ix_pagos_chas_pendientes
    ON pagos_chas(next_check_at) WHERE estado = 'PENDING';
COMMIT;
