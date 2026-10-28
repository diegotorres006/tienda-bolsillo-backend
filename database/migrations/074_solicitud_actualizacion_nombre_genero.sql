-- ============================================================
-- MIGRACIÓN 074 - Nombre, apellido y género propuestos en Nivel 1
-- ============================================================
-- El registro Nivel 0 pedía primer_nombre/apellido_paterno a TODOS los
-- clientes, sin importar el tipo de persona que declararan después en
-- Nivel 1 -- para Jurídica esos campos no tienen sentido (la identidad
-- que importa es la del representante legal, ya recogida vía
-- pre_*_representante desde la migración 071). El género tampoco se
-- pedía nunca para el cliente mismo, solo para el representante.
--
-- Se saca nombre/apellido/género del registro Nivel 0 y se agregan como
-- shadow fields de Nivel 1, igual que ya existen pre_fecha_nacimiento
-- (migración 070) y los pre_*_representante (migración 071):
--   - Natural / Extranjero (nacionalizado y no nacionalizado): el cliente
--     propone su nombre/apellido/género real junto con la identificación.
--   - Jurídica: no aplica -- el nombre a mostrar del cliente se sincroniza
--     desde pre_*_representante al aprobar (ver identity_update_service.py).
--
-- pre_sexo usa sexo_enum (mismo tipo que clientes.sexo) a diferencia de
-- pre_sexo_representante, que es VARCHAR(1) porque así quedó definido
-- clientes.sexo_representante en la migración 035 -- no se homologa acá
-- para no tocar una columna fuera del alcance de esta migración.
-- ============================================================

BEGIN;

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS pre_primer_nombre VARCHAR(30),
    ADD COLUMN IF NOT EXISTS pre_segundo_nombre VARCHAR(30),
    ADD COLUMN IF NOT EXISTS pre_apellido_paterno VARCHAR(30),
    ADD COLUMN IF NOT EXISTS pre_apellido_materno VARCHAR(30),
    ADD COLUMN IF NOT EXISTS pre_sexo sexo_enum;

COMMIT;
