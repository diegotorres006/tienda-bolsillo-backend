-- =============================================================================
-- MIGRACION 054 - VENTANA DE PAGO DE LA RESERVA
-- =============================================================================
-- La reserva deja de ser indefinida: al aceptar una oferta se guarda hasta
-- cuando el cliente tiene para pagar. Si vence sin pago, un job la libera,
-- descongela a las competidoras y el proveedor deja de quedar bloqueado
-- esperando un pago que no va a llegar.
--
-- Se guarda la fecha (y no solo el parametro) para que el plazo sea estable:
-- cambiar el parametro no debe mover el reloj de las reservas ya en curso, y
-- ambas partes tienen que ver exactamente el mismo vencimiento.
-- =============================================================================

BEGIN;

ALTER TABLE ofertas
    ADD COLUMN IF NOT EXISTS fecha_vencimiento_reserva TIMESTAMP NULL;

-- Solo se consultan las reservas vencidas, siempre filtrando por estado.
CREATE INDEX IF NOT EXISTS idx_ofertas_vencimiento_reserva
    ON ofertas (fecha_vencimiento_reserva)
    WHERE fecha_vencimiento_reserva IS NOT NULL;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'reserva_ventana_pago_minutos',
        '60'::jsonb,
        'Minutos que tiene el cliente para pagar tras aceptar una oferta antes de que la reserva se libere y las ofertas competidoras se descongelen'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
