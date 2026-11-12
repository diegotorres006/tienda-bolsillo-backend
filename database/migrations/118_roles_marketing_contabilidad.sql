-- ============================================================
-- MIGRACIÓN 118 - Roles internos MARKETING y CONTABILIDAD (DEF-04)
-- ============================================================

ALTER TYPE rol_usuario_enum ADD VALUE IF NOT EXISTS 'MARKETING';
ALTER TYPE rol_usuario_enum ADD VALUE IF NOT EXISTS 'CONTABILIDAD';
