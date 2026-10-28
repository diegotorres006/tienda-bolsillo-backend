-- =============================================================================
-- MIGRACION 064 - LIMITE DE INTENTOS Y RELOJ DE VALIDACION DEL COMPROBANTE
-- =============================================================================
-- Dos esperas sin freno en el mismo punto del ciclo:
--
-- 1. El cliente podia resubir comprobantes sin limite, y el proveedor
--    rechazarlos sin limite. El ciclo se repetia hasta que alguien se cansaba.
--
-- 2. La validacion del comprobante era la unica espera del ciclo SIN reloj.
--    Le pusimos plazo a la confirmacion del negocio, al pago del cliente y a
--    la ventana de reclamo; esta quedo afuera, con el dinero ya transferido y
--    sin que nadie tuviera que revisarla nunca.
--
-- Al agotarse los intentos o vencer el plazo, el caso pasa a la mesa de ayuda
-- en vez de quedar trabado. NO se cancela solo: el cliente ya transfirio el
-- dinero, y cerrar automaticamente lo dejaria pagado y sin pedido.
-- =============================================================================

BEGIN;

ALTER TABLE transacciones
    ADD COLUMN IF NOT EXISTS intentos_comprobante INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS fecha_limite_validacion TIMESTAMP NULL,
    ADD COLUMN IF NOT EXISTS requiere_soporte BOOLEAN NOT NULL DEFAULT FALSE;

-- Cola de la mesa de ayuda y barrido del job.
CREATE INDEX IF NOT EXISTS idx_transacciones_requiere_soporte
    ON transacciones (requiere_soporte)
    WHERE requiere_soporte IS TRUE;

CREATE INDEX IF NOT EXISTS idx_transacciones_limite_validacion
    ON transacciones (fecha_limite_validacion)
    WHERE fecha_limite_validacion IS NOT NULL;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'pago_intentos_max',
        '3'::jsonb,
        'Comprobantes que puede subir el cliente para un mismo pedido antes de que el caso pase a la mesa de ayuda'
    ),
    (
        'pago_sla_validacion_horas',
        '24'::jsonb,
        'Horas que tiene el proveedor para validar o rechazar un comprobante antes de que el caso escale a soporte'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
