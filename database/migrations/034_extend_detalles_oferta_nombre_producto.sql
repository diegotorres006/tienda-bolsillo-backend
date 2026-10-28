-- Migración 034: Ampliar nombre_producto en detalles_oferta
--
-- nombre_producto pasa de VARCHAR(30) a VARCHAR(100). El límite anterior
-- era insuficiente para sectores como ferreterías, pétreos o acabados
-- (ej. "Pintura esmalte sintético blanco 1 galón").
--
-- descripcion_producto ya es TEXT en la BD; su límite se relajó solo a
-- nivel de validación (Pydantic 50 -> 255) y no requiere cambio aquí.

ALTER TABLE detalles_oferta ALTER COLUMN nombre_producto TYPE VARCHAR(100);
