-- =============================================================================
-- MIGRACION 059 - CICLO DE CUSTODIA Y COMISION DE PLATAFORMA
-- =============================================================================
-- Prepara el escrow sin implementarlo todavia. La custodia es un eje distinto
-- del estado del pago -- un pago VERIFICADO puede tener el dinero en la
-- plataforma o no haber pasado nunca por ella -- asi que vive en su propia
-- columna en vez de mezclarse con estado_transaccion:
--
--   SIN_CUSTODIA -> el dinero fue directo del cliente al proveedor (hoy, todo)
--   RETENIDO     -> la plataforma lo tiene
--   LIBERADO     -> se pago al proveedor
--   REEMBOLSADO  -> se devolvio al cliente
--
-- Todas las transacciones existentes quedan en SIN_CUSTODIA, que es
-- exactamente lo que fueron: transferencias P2P y pagos en el local.
--
-- La comision se CALCULA y se registra, no se cobra: sin custodia del dinero
-- la plataforma no puede retenerla. Arranca en 0% para no cambiar ningun
-- monto al desplegar; subirla es cambiar un parametro, sin deploy.
-- =============================================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_custodia_enum') THEN
        CREATE TYPE estado_custodia_enum AS ENUM (
            'SIN_CUSTODIA', 'RETENIDO', 'LIBERADO', 'REEMBOLSADO'
        );
    END IF;
END $$;

ALTER TABLE transacciones
    ADD COLUMN IF NOT EXISTS estado_custodia estado_custodia_enum
        NOT NULL DEFAULT 'SIN_CUSTODIA',
    ADD COLUMN IF NOT EXISTS fecha_liberacion_custodia TIMESTAMP NULL,
    ADD COLUMN IF NOT EXISTS fecha_reembolso_custodia TIMESTAMP NULL;

-- Cola de fondos por liberar: el trabajo pendiente cuando entre el payout.
CREATE INDEX IF NOT EXISTS idx_transacciones_custodia_retenida
    ON transacciones (estado_custodia)
    WHERE estado_custodia = 'RETENIDO';

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'comision_plataforma_porcentaje',
        '0'::jsonb,
        'Porcentaje del monto del pedido que la plataforma registra como su comision. En 0 no cambia ningun monto; al subirlo, cada transaccion nueva guarda cuanto corresponde a la plataforma'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
