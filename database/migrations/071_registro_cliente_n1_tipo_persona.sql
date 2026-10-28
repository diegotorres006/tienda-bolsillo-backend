-- ============================================================
-- MIGRACIÓN 071 - Tipo de persona en Nivel 1 del registro por niveles
-- ============================================================
-- El Nivel 1 (verificación de identidad) solo pedía tipo_identificacion +
-- numero_identificacion, heredando tipo_persona/es_extranjero de los
-- valores fijos que puso el Nivel 0 (siempre 'N'/false, ver migración 070).
-- Esto dejaba sin camino real por el flujo por niveles a clientes
-- Jurídicos, Extranjeros no nacionalizados y Extranjeros nacionalizados.
--
-- Se agregan a solicitudes_actualizacion_identidad los shadow fields
-- necesarios para que el cliente proponga su tipo de persona real en N1
-- (y, cuando es Jurídica, los datos de su representante legal) igual que
-- ya existen pre_tipo_identificacion/pre_numero_identificacion/
-- pre_fecha_nacimiento desde las migraciones 033/070.
--
-- pre_tipo_persona reutiliza el tipo tipo_persona_enum ya existente
-- (creado en la migración base de clientes) -- no hace falta CREATE TYPE.
-- Los *_representante espejan 1:1 las columnas que la migración 035 ya
-- agregó a clientes, como VARCHAR sueltos (mismo criterio que
-- pre_tipo_identificacion, que tampoco es un tipo enum).
-- ============================================================

BEGIN;

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS pre_tipo_persona tipo_persona_enum,
    ADD COLUMN IF NOT EXISTS pre_es_extranjero boolean,
    ADD COLUMN IF NOT EXISTS pre_tipo_identificacion_representante VARCHAR(20),
    ADD COLUMN IF NOT EXISTS pre_numero_identificacion_representante VARCHAR(20),
    ADD COLUMN IF NOT EXISTS pre_primer_nombre_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS pre_segundo_nombre_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS pre_apellido_paterno_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS pre_apellido_materno_representante VARCHAR(50),
    ADD COLUMN IF NOT EXISTS pre_fecha_nacimiento_representante DATE,
    ADD COLUMN IF NOT EXISTS pre_sexo_representante VARCHAR(1);

COMMIT;
