-- ============================================================
-- MIGRACIÓN 076 - Fecha de constitución propuesta en Nivel 1 (Jurídica)
-- ============================================================
-- fecha_constitucion vivía en ClienteUpdateRequest como el único campo de
-- identidad editable sin aprobación de admin -- la misma puerta trasera que
-- ya se cerró para nombre/apellido/fecha_nacimiento (ver migración 074).
-- A diferencia de esos campos, tampoco tenía ningún formulario de Nivel 1
-- que la pidiera: quedaba huérfana, sin dueño real en el flujo de
-- verificación.
--
-- Se agrega como shadow field igual que el resto de Nivel 1 -- solo aplica
-- cuando pre_tipo_persona == J, junto al RUC y los datos del representante.
-- ============================================================

BEGIN;

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS pre_fecha_constitucion DATE;

COMMIT;
