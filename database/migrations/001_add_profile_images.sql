-- =========================================
-- MIGRATION: Add profile images for clients
-- and providers (Base64 stored)
-- =========================================

-- UUID support
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- =========================
--  IMAGES TABLE
-- =========================
CREATE TABLE IF NOT EXISTS "imagenes" (
  "id" UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  "contenido_base64" TEXT NOT NULL
);

COMMENT ON TABLE "imagenes" IS 'Almacena imágenes en formato Base64';

-- =========================
--  CLIENTES
-- =========================

-- 1. Agregar columna
ALTER TABLE "clientes"
ADD COLUMN IF NOT EXISTS "foto_perfil_id" UUID;

-- 2. Agregar Constraint
ALTER TABLE "clientes"
DROP CONSTRAINT IF EXISTS "fk_clientes_foto_perfil";

ALTER TABLE "clientes"
ADD CONSTRAINT "fk_clientes_foto_perfil"
FOREIGN KEY ("foto_perfil_id")
REFERENCES "imagenes" ("id");

-- =========================
--  PROVEEDORES
-- =========================

-- 1. Agregar columna
ALTER TABLE "proveedores"
ADD COLUMN IF NOT EXISTS "foto_perfil_id" UUID;

-- 2. Agregar Constraint
ALTER TABLE "proveedores"
DROP CONSTRAINT IF EXISTS "fk_proveedores_foto_perfil";

ALTER TABLE "proveedores"
ADD CONSTRAINT "fk_proveedores_foto_perfil"
FOREIGN KEY ("foto_perfil_id")
REFERENCES "imagenes" ("id");
