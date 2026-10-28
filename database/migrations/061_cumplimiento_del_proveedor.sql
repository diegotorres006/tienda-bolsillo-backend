-- =============================================================================
-- MIGRACION 061 - CUMPLIMIENTO DEL PROVEEDOR
-- =============================================================================
-- Hasta ahora la calificacion se mostraba pero no influia en el orden de las
-- ofertas: cumplir bien no traia una sola venta mas. Este contador es la pieza
-- que faltaba para poder medirlo.
--
-- Cuando un proveedor no confirma un pedido a tiempo, la reserva se libera y
-- la oferta vuelve a ACTIVO limpiando fecha_vencimiento_confirmacion -- es
-- decir, el incumplimiento no dejaba rastro. Se cuenta aparte porque es la
-- senal mas directa de si el negocio responde o no.
-- =============================================================================

BEGIN;

ALTER TABLE proveedores
    ADD COLUMN IF NOT EXISTS pedidos_no_confirmados INTEGER NOT NULL DEFAULT 0;

COMMIT;
