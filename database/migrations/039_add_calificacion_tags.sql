-- =============================================================================
-- MIGRACIÓN 039 - TAGS RÁPIDOS DE CALIFICACIÓN
-- =============================================================================
-- Permite adjuntar tags rápidos (ej. "Demoró más de lo esperado") a una
-- calificación entre usuarios, como alternativa de baja fricción al
-- comentario libre cuando la puntuación es baja.
-- =============================================================================

ALTER TABLE calificaciones
ADD COLUMN IF NOT EXISTS tags TEXT[];
