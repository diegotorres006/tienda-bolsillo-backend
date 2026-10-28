-- ============================================================
-- 015_fix_call_event_constraint.sql
-- Asegura que la tabla mensajes acepte los tipos CALL y EVENT.
-- Es idempotente: se puede correr aunque 014 ya incluyera este fix.
-- ============================================================

-- Eliminar constraint inline auto-generado por PostgreSQL en CREATE TABLE
ALTER TABLE mensajes
    DROP CONSTRAINT IF EXISTS mensajes_tipo_contenido_check;

-- Eliminar constraint nombrado (si existe de una ejecución previa)
ALTER TABLE mensajes
    DROP CONSTRAINT IF EXISTS chk_mensaje_tipo_contenido;

-- Constraint definitivo con todos los tipos válidos
ALTER TABLE mensajes
    ADD CONSTRAINT chk_mensaje_tipo_contenido
    CHECK (tipo_contenido IN ('TEXT', 'IMAGE', 'CALL', 'EVENT'));
