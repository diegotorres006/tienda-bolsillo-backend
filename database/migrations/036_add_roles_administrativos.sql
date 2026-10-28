-- Nuevos roles administrativos/internos para gestion de plataforma, seguridad,
-- soporte, auditoria y analitica de negocio (RBAC granular).

ALTER TYPE "rol_usuario_enum" ADD VALUE IF NOT EXISTS 'ADMIN_PLATAFORMA';
ALTER TYPE "rol_usuario_enum" ADD VALUE IF NOT EXISTS 'ADMIN_SEGURIDAD';
ALTER TYPE "rol_usuario_enum" ADD VALUE IF NOT EXISTS 'SOPORTE_VENTAS';
ALTER TYPE "rol_usuario_enum" ADD VALUE IF NOT EXISTS 'AUDITOR_SEGURIDAD';
ALTER TYPE "rol_usuario_enum" ADD VALUE IF NOT EXISTS 'ANALISTA_NEGOCIO';
