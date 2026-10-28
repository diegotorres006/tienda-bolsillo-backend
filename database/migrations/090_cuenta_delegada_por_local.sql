-- ============================================================
-- MIGRACIÓN 090 - Cuentas delegadas por sucursal + reclamo de solicitudes
-- ============================================================
-- Fase 2 (HU-2a) del plan de matriz/sucursales: hasta ahora un Proveedor
-- tenía un único Usuario dueño y el backend siempre resolvía el local activo
-- como locales[0], sin importar cuántas sucursales existieran. Esto agrega:
--
-- 1. `usuarios.local_operado_id`: marca a un Usuario como cuenta delegada de
--    un LocalProveedor concreto (login propio de sucursal, sin gestión de
--    empleados/RRHH). Nunca coexiste con un Proveedor propio -- se crea
--    recién al activar una invitación, nunca por autoregistro.
-- 2. `invitaciones_local`: token + expiración de 72h para materializar esa
--    cuenta delegada, mismo patrón de "draft antes de persistir" que ya usa
--    email_pre_verification para el registro normal. Un local admite una
--    sola invitación viva a la vez (columna unique).
-- 3. `solicitudes.reclamada_por_local_id` / `reclamada_expira_en`: soft lock
--    (Brecha 5) para que dos locales de la misma red no oferten el mismo
--    pedido a la vez -- el primero que abre el formulario la reclama por un
--    TTL corto, liberándola si abandona sin enviar.
--
-- Es re-ejecutable: las columnas usan IF NOT EXISTS y la tabla usa
-- CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

ALTER TABLE usuarios
    ADD COLUMN IF NOT EXISTS local_operado_id INTEGER
        REFERENCES locales_proveedor (id);

COMMENT ON COLUMN usuarios.local_operado_id IS
    'FK al LocalProveedor que este Usuario opera como cuenta delegada de sucursal. NULL para dueños y clientes.';

CREATE TABLE IF NOT EXISTS invitaciones_local (
    id SERIAL PRIMARY KEY,
    local_id INTEGER NOT NULL UNIQUE REFERENCES locales_proveedor (id) ON DELETE CASCADE,
    email VARCHAR(100) NOT NULL,
    token VARCHAR(64) NOT NULL UNIQUE,
    invitado_por_usuario_id INTEGER NOT NULL REFERENCES usuarios (id),
    expires_at TIMESTAMP NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT now()
);

COMMENT ON TABLE invitaciones_local IS
    'Invitación pendiente de activación para la cuenta delegada de un local. Se borra al activarse o al reenviarse.';

ALTER TABLE solicitudes
    ADD COLUMN IF NOT EXISTS reclamada_por_local_id INTEGER
        REFERENCES locales_proveedor (id),
    ADD COLUMN IF NOT EXISTS reclamada_expira_en TIMESTAMP;

COMMENT ON COLUMN solicitudes.reclamada_por_local_id IS
    'Local que está respondiendo esta solicitud ahora mismo (soft lock por red, Brecha 5). NULL = libre.';
COMMENT ON COLUMN solicitudes.reclamada_expira_en IS
    'Vencimiento del reclamo. Pasado este instante, cualquier local de la red puede volver a reclamarla.';

COMMIT;
