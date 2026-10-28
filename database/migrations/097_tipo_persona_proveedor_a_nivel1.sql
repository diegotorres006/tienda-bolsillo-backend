-- ============================================================
-- MIGRACIÓN 097 - tipo_persona de proveedor se mueve a Nivel 1
-- ============================================================
-- La migración 096 dejó tipo_persona en Nivel 0 (declaración libre, sin
-- prueba) para no complicar la generación de codigo_proveedor
-- (PR-{TIPO}-{SECUENCIA}). Se revierte esa decisión: tipo_persona pasa a
-- pedirse junto con RUC/cédula en Nivel 1
-- (POST /identity-updates/provider/{id}), igual que ya hace Cliente con
-- pre_tipo_persona.
--
-- codigo_proveedor ya no puede depender de tipo_persona al generarse en
-- Nivel 0 -- signup_service.py usa un prefijo "PEND" mientras no se
-- conoce el tipo; el código no se renombra después al completarse
-- Nivel 1 (es un identificador ya asignado, no vale la pena reescribirlo).
--
-- Grandfathering: todo proveedor existente ya tiene tipo_persona (nunca
-- hubo alta sin ese dato hasta ahora), así que no requiere backfill.
-- ============================================================

BEGIN;

ALTER TABLE proveedores ALTER COLUMN tipo_persona DROP NOT NULL;

COMMIT;
