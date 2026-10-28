-- Migración 031: Agregar mime_type y orden a la tabla documentos
-- Propósito: Soportar imágenes (JPEG, PNG, etc.) además de PDFs en documentos habilitantes.
-- Los documentos de tipo cédula pueden requerir múltiples imágenes (ej: cara delantera y trasera).

ALTER TABLE documentos ADD COLUMN IF NOT EXISTS mime_type VARCHAR(100) NOT NULL DEFAULT 'application/pdf',
                                                                                        ADD COLUMN IF NOT EXISTS orden SMALLINT NOT NULL DEFAULT 1;

-- Retrocompatibilidad: documentos existentes son PDFs en posición 1

UPDATE documentos
SET mime_type = 'application/pdf',
    orden = 1
WHERE mime_type IS NULL
    OR orden IS NULL;

COMMENT ON COLUMN documentos.mime_type IS 'MIME type del archivo almacenado: application/pdf, image/jpeg, image/png, image/gif, image/bmp, etc.';

COMMENT ON COLUMN documentos.orden IS 'Orden del archivo dentro del mismo tipo de documento (1 = principal/delantera, 2 = trasera, etc.).';