BEGIN;
CREATE TABLE IF NOT EXISTS pagos_tarjeta (
    referencia UUID PRIMARY KEY,
    historial_id INTEGER NOT NULL UNIQUE REFERENCES historial_pagos(id),
    suscripcion_id INTEGER NOT NULL REFERENCES suscripciones(id),
    marca_tarjeta VARCHAR(30) NOT NULL,
    ultimos_cuatro VARCHAR(4) NOT NULL,
    titular VARCHAR(150) NOT NULL,
    gateway_reference VARCHAR(128) UNIQUE,
    codigo_autorizacion VARCHAR(64),
    estado VARCHAR(20) NOT NULL CHECK (
        estado IN ('CREATING', 'PENDING', 'APPROVED', 'REJECTED', 'FAILED', 'REFUNDED')
    ),
    notified_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS solicitudes_pago_tarjeta (
    checkout_key UUID PRIMARY KEY,
    referencia UUID NOT NULL REFERENCES pagos_tarjeta(referencia)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_pagos_tarjeta_abiertos
    ON pagos_tarjeta(suscripcion_id) WHERE estado IN ('CREATING', 'PENDING');

CREATE INDEX IF NOT EXISTS ix_pagos_tarjeta_gateway_ref
    ON pagos_tarjeta(gateway_reference);

COMMIT;
