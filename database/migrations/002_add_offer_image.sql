-- =========================================
-- MIGRATION: Offer images (Base64, 1:1)
-- =========================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- =========================
--  TABLA IMAGENES OFERTA
-- =========================
CREATE TABLE IF NOT EXISTS "imagenes_oferta" (
  "id" UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  "contenido_base64" TEXT NOT NULL,
  "created_at" TIMESTAMP DEFAULT now()
);

COMMENT ON TABLE "imagenes_oferta" IS 'Imágenes asociadas a ofertas (Base64)';
COMMENT ON COLUMN "imagenes_oferta"."contenido_base64" IS 'Imagen de la oferta codificada en Base64';

-- =========================
--  OFERTAS -> REFERENCIA
-- =========================

-- 1. Agregar columna (Esto sí soporta IF NOT EXISTS)
ALTER TABLE "ofertas"
ADD COLUMN IF NOT EXISTS "imagen_id" UUID;

-- 2. Gestionar la Constraint
-- Primero la borramos si existe para evitar error al recrearla
ALTER TABLE "ofertas"
DROP CONSTRAINT IF EXISTS "fk_ofertas_imagen";

-- Luego la creamos (sin IF NOT EXISTS)
ALTER TABLE "ofertas"
ADD CONSTRAINT "fk_ofertas_imagen"
FOREIGN KEY ("imagen_id")
REFERENCES "imagenes_oferta" ("id");

-- 3. Agregar comentario
COMMENT ON COLUMN "ofertas"."imagen_id"
IS 'Referencia a la imagen asociada a la oferta (una sola imagen)';