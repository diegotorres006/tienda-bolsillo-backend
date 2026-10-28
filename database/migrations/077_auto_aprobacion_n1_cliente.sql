-- ============================================================
-- MIGRACIÓN 077 - Auto-aprobación de identidad Nivel 1 (cliente)
-- ============================================================
-- La aprobación de identidad de cliente dejó de esperar a un admin: en
-- cuanto pasan los gates automáticos ya existentes (checksum de cédula/RUC,
-- unicidad, edad, documentos requeridos, magic-bytes de archivo),
-- submit_actualizacion_cliente resuelve la solicitud como APROBADO en el
-- mismo request. No se agrega un valor nuevo a
-- estado_solicitud_actualizacion_enum (ALTER TYPE ... ADD VALUE no es
-- usable en la misma transacción que lo crea) -- en su lugar, este booleano
-- distingue el camino automático del manual/admin para que soporte pueda
-- auditar después sin mezclarlo con aprobaciones humanas.
--
-- revisado_por queda NULL cuando auto_aprobado es true (nadie humano la
-- revisó); no se inventa un usuario "sistema".
-- ============================================================

BEGIN;

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS auto_aprobado BOOLEAN NOT NULL DEFAULT FALSE;

CREATE INDEX IF NOT EXISTS ix_solicitud_actualizacion_auto_aprobado
    ON solicitudes_actualizacion_identidad (auto_aprobado)
    WHERE auto_aprobado = true;

COMMIT;
