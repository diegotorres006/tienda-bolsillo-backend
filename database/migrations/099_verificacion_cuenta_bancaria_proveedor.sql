-- ============================================================
-- MIGRACIÓN 099 - Verificación de cuenta bancaria ligada a identidad
-- ============================================================
-- Hoy Nivel 1 de proveedor ya exige subir un certificado bancario
-- (CERT_BANCARIO), pero es un archivo suelto: nunca se conecta con una
-- Cuenta real (banco, número, titular). La cuenta bancaria de verdad se
-- agrega después, aparte, en el perfil (POST /cuentas/), sin ningún
-- documento de respaldo ni revisión.
--
-- Esta migración:
--   1) agrega 'PENDIENTE_VERIFICACION' y 'RECHAZADA' a estado_cuenta_enum:
--      una cuenta nueva nace sin poder usarse para cobrar/retirar hasta
--      que un admin revise su documento de respaldo.
--   2) agrega 'NOMBRAMIENTO_REPRESENTANTE' a tipo_documento_enum: para
--      cuando tipo_persona es Jurídica, el nombramiento del representante
--      legal pasa a ser un documento requerido de Nivel 1, igual que
--      RUC/cédula/certificado bancario.
--   3) agrega documentos.cuenta_id (FK nullable a cuentas.id): mismo
--      patrón polimórfico que ya usan proveedor_id/cliente_id/
--      solicitud_actualizacion_id en esa misma tabla.
--   4) agrega solicitudes_actualizacion_identidad.cuenta_id (FK nullable
--      a cuentas.id): permite que la misma solicitud sirva para dos
--      casos sin duplicar el modelo de aprobación -- en el alta inicial
--      de Nivel 1 la solicitud trae identidad + cuenta_id en la misma
--      fila (un solo review aprueba ambas cosas juntas); al agregar una
--      cuenta después de Nivel 1, la solicitud trae solo cuenta_id (los
--      pre_* de identidad quedan NULL) y usa el mismo inbox/endpoints de
--      aprobar-rechazar que ya existen para identidad.
--
-- ALTER TYPE ... ADD VALUE no puede usarse en la misma transacción que lo
-- consume, pero esta migración solo agrega los valores (no los consume),
-- así que corre sin problema dentro del BEGIN/COMMIT (mismo razonamiento
-- que la 096).
-- ============================================================

BEGIN;

ALTER TYPE estado_cuenta_enum ADD VALUE IF NOT EXISTS 'PENDIENTE_VERIFICACION';
ALTER TYPE estado_cuenta_enum ADD VALUE IF NOT EXISTS 'RECHAZADA';

ALTER TYPE tipo_documento_enum ADD VALUE IF NOT EXISTS 'NOMBRAMIENTO_REPRESENTANTE';

ALTER TABLE documentos
    ADD COLUMN IF NOT EXISTS cuenta_id INTEGER REFERENCES cuentas(id);

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS cuenta_id INTEGER REFERENCES cuentas(id);

COMMIT;
