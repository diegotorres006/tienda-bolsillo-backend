-- =============================================================================
-- MIGRACIÓN 041 - SOLICITUDES DESCARTADAS
-- =============================================================================
-- Registra qué solicitudes descartó cada proveedor, para excluirlas de su
-- listado de solicitudes disponibles.
-- =============================================================================

CREATE TABLE IF NOT EXISTS solicitudes_descartadas (

    proveedor_id INTEGER NOT NULL
        REFERENCES proveedores(id)
        ON DELETE CASCADE,

    solicitud_id INTEGER NOT NULL
        REFERENCES solicitudes(id)
        ON DELETE CASCADE,

    created_at TIMESTAMP NOT NULL DEFAULT NOW(),

    PRIMARY KEY (proveedor_id, solicitud_id)

);

CREATE INDEX IF NOT EXISTS idx_sd_proveedor ON solicitudes_descartadas(proveedor_id);
CREATE INDEX IF NOT EXISTS idx_sd_solicitud ON solicitudes_descartadas(solicitud_id);
