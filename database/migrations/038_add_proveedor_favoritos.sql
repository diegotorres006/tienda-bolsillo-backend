-- =============================================================================
-- MIGRACIÓN 038 - PROVEEDORES FAVORITOS
-- =============================================================================
-- Permite que un cliente marque como favorito al proveedor con el que cerró
-- una transacción, desde la pantalla de calificación.
-- =============================================================================

CREATE TABLE IF NOT EXISTS proveedores_favoritos (

    cliente_id INTEGER NOT NULL
        REFERENCES clientes(id)
        ON DELETE CASCADE,

    proveedor_id INTEGER NOT NULL
        REFERENCES proveedores(id)
        ON DELETE CASCADE,

    created_at TIMESTAMP NOT NULL DEFAULT NOW(),

    PRIMARY KEY (cliente_id, proveedor_id)

);

CREATE INDEX IF NOT EXISTS idx_pf_cliente
ON proveedores_favoritos(cliente_id);

CREATE INDEX IF NOT EXISTS idx_pf_proveedor
ON proveedores_favoritos(proveedor_id);
