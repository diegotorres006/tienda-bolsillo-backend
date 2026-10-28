-- =============================================================================
-- MIGRACIÓN 040 - TAGS RÁPIDOS DE CALIFICACIÓN DE LA APP
-- =============================================================================
-- Permite adjuntar tags rápidos (razones predefinidas por nivel de
-- calificación, ej. "La app se cerró sin noticia previa") a una calificación
-- de la app, igual que la migración 039 lo hizo para calificaciones entre
-- usuarios.
-- =============================================================================

ALTER TABLE calificaciones_app
ADD COLUMN IF NOT EXISTS tags TEXT[];
