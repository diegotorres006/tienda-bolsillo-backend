-- =============================================================================
-- MIGRACIÓN 021 - ACTUALIZAR NOMBRES Y ORDEN DE CATEGORÍAS
-- =============================================================================
-- Añade columna `orden` a la tabla categorías para controlar el orden de
-- presentación desde el backend.
-- Actualiza los nombres oficiales de las categorías del sector PRODUCTOS.
-- =============================================================================


-- -----------------------------------------------------------------------------
-- 1. AÑADIR COLUMNA ORDEN
-- -----------------------------------------------------------------------------

ALTER TABLE categorias
ADD COLUMN IF NOT EXISTS orden INTEGER NOT NULL DEFAULT 999;

CREATE INDEX IF NOT EXISTS idx_categorias_orden ON categorias(orden);


-- -----------------------------------------------------------------------------
-- 2. ACTUALIZAR NOMBRES Y ORDEN — SECTOR PRODUCTOS
-- -----------------------------------------------------------------------------

UPDATE categorias
SET nombre = 'Tienda de barrio, Negocio y micromercado', orden = 1
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%tienda%barrio%' OR nombre ILIKE '%negocio%' OR nombre ILIKE '%micromercado%');

UPDATE categorias
SET nombre = 'Construcción y Hogar', orden = 2
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND nombre ILIKE '%construcci%';

UPDATE categorias
SET nombre = 'Terminados para el hogar y oficina', orden = 3
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%terminado%' OR nombre ILIKE '%hogar%oficina%' OR nombre ILIKE '%hogar y oficina%');

UPDATE categorias
SET nombre = 'Salud y Nutrición', orden = 4
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND nombre ILIKE '%salud%';

UPDATE categorias
SET nombre = 'Veterinaria, Agropecuaria, Insumos', orden = 5
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%veterinaria%' OR nombre ILIKE '%agropecuaria%' OR nombre ILIKE '%insumo%');

UPDATE categorias
SET nombre = 'Tecnología y Electrónica de consumo', orden = 6
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%tecnolog%' OR nombre ILIKE '%electr%nica%');

UPDATE categorias
SET nombre = 'Comercio y Electrodoméstico', orden = 7
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%electrodom%' OR nombre ILIKE '%comercio%electrodom%');

UPDATE categorias
SET nombre = 'Boutique e Implemento Deportivo', orden = 8
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%boutique%' OR nombre ILIKE '%deport%' OR nombre ILIKE '%implemento%');

UPDATE categorias
SET nombre = 'Vehículo, Repuesto y Accesorio', orden = 9
WHERE sector_id = (SELECT id FROM sectores WHERE nombre = 'PRODUCTOS')
  AND (nombre ILIKE '%veh%culo%' OR nombre ILIKE '%repuesto%' OR nombre ILIKE '%automotri%');


-- -----------------------------------------------------------------------------
-- 3. "OTRA" SIEMPRE AL FINAL (orden = 999)
-- -----------------------------------------------------------------------------

UPDATE categorias SET nombre = 'Otra', orden = 999
WHERE nombre ILIKE 'otro';
