-- ============================================================
-- MIGRACIÓN 070 - Registro de cliente por niveles (N0/N1)
-- ============================================================
-- El registro de cliente pasa de un solo paso atómico (cédula +
-- documento obligatorios desde el alta) a un flujo por niveles estilo
-- TaskRabbit:
--   N0: cuenta creada solo con datos básicos, sin cédula ni documento.
--   N1: el cliente sube cédula + documento + fecha de nacimiento, un
--       admin de soporte revisa y aprueba antes de que pueda pedir,
--       pagar o recibir.
--
-- Esto requiere:
--   1) un eje nuevo "nivel_registro" en clientes, independiente de
--      "estado" (que sigue significando cuenta habilitada/deshabilitada).
--   2) relajar tipo_identificacion/numero_identificacion a NULL en N0
--      (el UNIQUE de numero_identificacion no se toca: Postgres permite
--      múltiples NULL en un UNIQUE estándar).
--   3) una columna nueva en solicitudes_actualizacion_identidad para
--      capturar la fecha de nacimiento propuesta en N1 (no existía como
--      shadow field hasta ahora).
--
-- Grandfathering: todo cliente existente hoy tiene numero_identificacion
-- no nulo (el registro viejo lo pedía siempre desde el alta), así que se
-- marca N1_APROBADO retroactivamente sin revisión humana adicional -- en
-- la práctica esa revisión tampoco ocurría hasta ahora (no existía
-- pantalla admin para hacerla), así que esto solo formaliza el estado de
-- hecho sin bloquear a clientes que ya operan.
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'nivel_registro_cliente_enum') THEN
        CREATE TYPE nivel_registro_cliente_enum AS ENUM (
            'N0', 'N1_PENDIENTE', 'N1_APROBADO', 'N1_RECHAZADO'
        );
    END IF;
END
$$;

ALTER TABLE clientes
    ADD COLUMN IF NOT EXISTS nivel_registro nivel_registro_cliente_enum NOT NULL DEFAULT 'N0';

ALTER TABLE clientes ALTER COLUMN tipo_identificacion DROP NOT NULL;
ALTER TABLE clientes ALTER COLUMN numero_identificacion DROP NOT NULL;

ALTER TABLE solicitudes_actualizacion_identidad
    ADD COLUMN IF NOT EXISTS pre_fecha_nacimiento date;

-- Grandfathering (ver nota arriba).
UPDATE clientes SET nivel_registro = 'N1_APROBADO' WHERE numero_identificacion IS NOT NULL;

COMMIT;
