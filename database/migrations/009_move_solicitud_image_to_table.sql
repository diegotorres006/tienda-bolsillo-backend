-- Migration 009: Move solicitud images to dedicated table and add titulo field
-- Description: Replace solicitudes.foto_base64 with FK to imagenes_solicitudes and add titulo column
-- Date: 2026-01-14

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- tabla nueva para almacenar imágenes de solicitudes
CREATE TABLE IF NOT EXISTS imagenes_solicitudes (
    id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
    contenido_base64 TEXT NOT NULL,
    created_at TIMESTAMP DEFAULT now()
);

-- agregar nuevas columnas a la tabla solicitudes
ALTER TABLE solicitudes
    ADD COLUMN titulo VARCHAR(150) NOT NULL DEFAULT '';

ALTER TABLE solicitudes
    ADD COLUMN imagen_id UUID;

-- agregar clave foránea a la nueva tabla de imágenes
ALTER TABLE solicitudes
    ADD CONSTRAINT solicitudes_imagen_id_fkey FOREIGN KEY (imagen_id)
        REFERENCES imagenes_solicitudes (id);

-- Migrar datos de foto_base64 a la nueva tabla imagenes_solicitudes
WITH inserted AS (
    INSERT INTO imagenes_solicitudes (contenido_base64, created_at)
    SELECT foto_base64, created_at
    FROM solicitudes
    WHERE foto_base64 IS NOT NULL
    RETURNING id, contenido_base64
)
UPDATE solicitudes s
SET imagen_id = i.id
FROM inserted i
WHERE s.foto_base64 = i.contenido_base64;

-- eliminar la columna foto_base64 de la tabla solicitudes
ALTER TABLE solicitudes
    DROP COLUMN IF EXISTS foto_base64;

COMMENT ON COLUMN solicitudes.imagen_id IS 'Referencia a imagen almacenada en imagenes_solicitudes';
COMMENT ON COLUMN solicitudes.titulo IS 'Título visible de la solicitud';
