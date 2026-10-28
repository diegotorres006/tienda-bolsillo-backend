-- ============================================================
-- MIGRACIÓN 098 - Razón social propuesta en Nivel 1 de proveedor
-- ============================================================
-- razon_social vive en Proveedor (ver Proveedor.py) pero no tenía ningún
-- punto de la UI activa donde el proveedor pudiera declararla ni
-- corregirla: el registro Nivel 0 (RegistroNegocioScreen) solo pide
-- nombre_comercial, y en "Editar perfil" razon_social se muestra de solo
-- lectura. Quedaba huérfana, igual que fecha_constitucion antes de la
-- migración 076.
--
-- Se agrega como shadow field de Nivel 1, junto a RUC/cédula/fecha de
-- creación de la empresa -- mismo patrón que el resto de columnas pre_*
-- de esta tabla.
-- ============================================================

BEGIN;

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS pre_razon_social VARCHAR(255);

COMMIT;
