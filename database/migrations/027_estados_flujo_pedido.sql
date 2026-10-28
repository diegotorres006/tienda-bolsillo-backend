-- Nuevos estados para el flujo completo de una orden:
-- EN_PROCESO: pago validado por el proveedor, entrega en marcha
-- COMPLETADA: cliente confirmó recepción del pedido
-- ALTER TYPE ADD VALUE no puede ejecutarse dentro de BEGIN/COMMIT
ALTER TYPE "estado_enum" ADD VALUE IF NOT EXISTS 'EN_PROCESO';
ALTER TYPE "estado_enum" ADD VALUE IF NOT EXISTS 'COMPLETADA';

-- Marca si una notificación pertenece a una orden ya completada.
-- Permite el sub-filtro "Pendientes" en la pantalla de notificaciones
-- sin necesidad de JOINs: la columna se actualiza en bulk cuando
-- una orden llega a COMPLETADA (confirmar_by_transaccion).
ALTER TABLE notificaciones
ADD COLUMN es_finalizada BOOLEAN NOT NULL DEFAULT FALSE;

