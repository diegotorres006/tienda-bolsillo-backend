-- ============================================================
-- MIGRACIÓN 075 - Único PENDIENTE por perfil en solicitudes_actualizacion_identidad
-- ============================================================
-- _assert_no_pending() en identity_update_service.py hace un SELECT antes de
-- insertar, sin lock -- dos envíos simultáneos del mismo cliente/proveedor
-- podrían ambos pasar el chequeo y terminar con dos filas PENDIENTE para el
-- mismo perfil. La garantía real tiene que vivir en la BD, no en el orden de
-- ejecución del código Python.
--
-- Índice único parcial (Postgres): solo aplica a filas con estado PENDIENTE,
-- así que aprobar/rechazar una solicitud libera el hueco para la siguiente
-- sin necesidad de tocar este índice. Un choque acá cae en el IntegrityError
-- que submit_actualizacion_cliente/proveedor ya capturan y mapean a 500 --
-- caso raro de carrera, no hace falta un mensaje de negocio especial.
-- ============================================================

BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS ux_solicitud_actualizacion_cliente_pendiente
    ON solicitudes_actualizacion_identidad (cliente_id)
    WHERE estado = 'PENDIENTE' AND cliente_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_solicitud_actualizacion_proveedor_pendiente
    ON solicitudes_actualizacion_identidad (proveedor_id)
    WHERE estado = 'PENDIENTE' AND proveedor_id IS NOT NULL;

COMMIT;
