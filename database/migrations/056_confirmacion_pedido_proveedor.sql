-- =============================================================================
-- MIGRACION 056 - CONFIRMACION DEL PEDIDO POR EL PROVEEDOR
-- =============================================================================
-- El proveedor confirma que puede atender el pedido ANTES de que el cliente
-- pague. Antes, el pago en el local creaba la entrega sin que el negocio
-- hubiera aceptado nada.
--
-- El orden es secuencial y no paralelo a proposito: si el cliente pagara
-- primero y el proveedor rechazara despues, habria que devolver dinero -- y
-- hoy no existe ninguna ruta de reembolso.
--
--   RESERVADA -> esperando confirmacion del proveedor (reloj: SLA)
--   ACEPTADA  -> confirmada, esperando pago del cliente (reloj: ventana)
--
-- acepta_pedidos_automaticamente arranca en TRUE para no cambiar el
-- comportamiento actual: mientras la app del proveedor no tenga la pantalla
-- para confirmar, un default en FALSE haria que todos los pedidos vencieran.
-- =============================================================================

BEGIN;

ALTER TABLE ofertas
    ADD COLUMN IF NOT EXISTS fecha_vencimiento_confirmacion TIMESTAMP NULL;

CREATE INDEX IF NOT EXISTS idx_ofertas_vencimiento_confirmacion
    ON ofertas (fecha_vencimiento_confirmacion)
    WHERE fecha_vencimiento_confirmacion IS NOT NULL;

ALTER TABLE proveedores
    ADD COLUMN IF NOT EXISTS acepta_pedidos_automaticamente BOOLEAN NOT NULL DEFAULT TRUE;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'reserva_sla_confirmacion_minutos',
        '15'::jsonb,
        'Minutos que tiene el proveedor para confirmar un pedido reservado antes de que la reserva se libere y el cliente recupere sus otras ofertas'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
