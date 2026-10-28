-- =========================================
-- MIGRATION: Banners de publicidad (Base64)
-- =========================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

CREATE TABLE IF NOT EXISTS "banners_publicidad" (
  "id" UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  "contenido_base64" TEXT NOT NULL,
  "titulo" VARCHAR(120),
  "activo" BOOLEAN NOT NULL DEFAULT true,
  "orden" INTEGER NOT NULL DEFAULT 0,
  "fecha_inicio" TIMESTAMP,
  "fecha_fin" TIMESTAMP,
  "created_at" TIMESTAMP DEFAULT now(),
  "updated_at" TIMESTAMP DEFAULT now()
);

COMMENT ON TABLE "banners_publicidad" IS 'Banners publicitarios gestionados por ADMIN_PLATAFORMA (Base64)';
COMMENT ON COLUMN "banners_publicidad"."contenido_base64" IS 'Imagen del banner en Base64';
COMMENT ON COLUMN "banners_publicidad"."orden" IS 'Orden de presentación en el carousel cuando hay múltiples banners activos';
COMMENT ON COLUMN "banners_publicidad"."fecha_inicio" IS 'Inicio de vigencia de la campaña (NULL = ya vigente)';
COMMENT ON COLUMN "banners_publicidad"."fecha_fin" IS 'Fin de vigencia de la campaña (NULL = sin fecha de expiración)';

CREATE INDEX IF NOT EXISTS "idx_banners_publicidad_activo_orden" ON "banners_publicidad" ("activo", "orden");
