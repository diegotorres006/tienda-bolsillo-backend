-- Almacena documentos PDF en binario dentro de la tabla documentos
ALTER TABLE documentos
ADD COLUMN IF NOT EXISTS contenido_pdf BYTEA;

-- Mantener compatibilidad con documentos históricos guardados en filesystem
ALTER TABLE documentos
ALTER COLUMN ruta_archivo DROP NOT NULL;