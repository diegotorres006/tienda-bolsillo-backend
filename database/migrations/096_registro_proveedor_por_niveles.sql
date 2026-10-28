-- ============================================================
-- MIGRACIÓN 096 - Registro de proveedor por niveles (N0/N1)
-- ============================================================
-- Mismo patrón que la 070 (registro de cliente por niveles), aplicado a
-- proveedor. A diferencia de cliente, proveedor no necesita un eje nuevo:
-- estado_proveedor_enum ya significa "qué tan verificado está" (a
-- diferencia de estado_cliente_enum, que solo era cuenta habilitada/
-- deshabilitada) -- solo le falta un valor para distinguir "todavía no
-- envió nada a revisión" (N0) de "ya envió, en cola" (PENDIENTE, que ya
-- existe).
--
-- Esto requiere:
--   1) un valor nuevo 'PERFIL_INCOMPLETO' en estado_proveedor_enum, que
--      pasa a ser el estado inicial de un proveedor que se registra sin
--      RUC/cédula/documentos todavía.
--   2) relajar ruc a NULL en N0 (el UNIQUE no se toca: Postgres permite
--      múltiples NULL en un UNIQUE estándar). cedula ya era nullable.
--   3) relajar direcciones.referencia a NULL: N0 solo captura un pin de
--      mapa (latitud/longitud), sin punto de referencia todavía -- eso se
--      completa después junto con el resto de la dirección.
--
-- Grandfathering: todo proveedor existente hoy tiene ruc no nulo (el
-- registro atómico legado lo pedía siempre desde el alta), así que su
-- estado real (PENDIENTE/ACTIVO/INACTIVO) no cambia -- PERFIL_INCOMPLETO
-- solo aplica a proveedores nuevos que se registren con el flujo N0/N1.
--
-- ALTER TYPE ... ADD VALUE no puede usarse en la misma transacción que lo
-- consume, pero esta migración solo agrega el valor (no lo consume), así
-- que corre sin problema dentro del BEGIN/COMMIT (mismo razonamiento que
-- la 072).
-- ============================================================

BEGIN;

ALTER TYPE estado_proveedor_enum ADD VALUE IF NOT EXISTS 'PERFIL_INCOMPLETO';

ALTER TABLE proveedores ALTER COLUMN ruc DROP NOT NULL;

ALTER TABLE direcciones ALTER COLUMN referencia DROP NOT NULL;

COMMIT;
