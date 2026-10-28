-- ============================================================
-- MIGRACIÓN 087 - Un pedido y una oferta pueden llevar varias fotos
-- ============================================================
-- La relación era 1:1 y con la clave del lado equivocado: `solicitudes`
-- apuntaba a `imagenes_solicitudes`, así que la imagen no sabía a qué pedido
-- pertenecía. Eso ya obligaba a una consulta inversa solo para autorizar
-- quién la ve, y hacía imposible tener más de una.
--
-- En vez de una tabla nueva, la tabla de imágenes gana el `solicitud_id` que
-- le faltaba y pasa a ser la tabla hija. Así no se duplica el contenido de la
-- foto de portada, que es lo que pasaría con una tabla aparte.
--
-- `solicitudes.imagen_id` se conserva y pasa a significar "la portada": es la
-- foto que se muestra en las tarjetas y en el chat. Está desnormalizada a
-- propósito — el listado del proveedor pinta una foto por pedido y no debería
-- hacer un join para eso — y la mantiene el repositorio, que es el único
-- lugar que escribe imágenes.
--
-- La referencia queda circular (solicitudes -> imagen de portada, imagen ->
-- solicitud). Postgres lo admite; el ORM lo resuelve con post_update.
--
-- Es re-ejecutable: las columnas usan IF NOT EXISTS y la clave foránea se
-- suelta antes de volver a crearse.
--
-- Se borran las imágenes huérfanas: sin un pedido que las referencie no hay
-- forma de pedirlas —el endpoint autoriza justamente por el pedido— así que
-- solo ocupan espacio y guardan una foto de alguien que ya no es alcanzable.
-- ============================================================

BEGIN;

-- ── Pedidos ────────────────────────────────────────────────
ALTER TABLE imagenes_solicitudes
    ADD COLUMN IF NOT EXISTS solicitud_id INTEGER,
    ADD COLUMN IF NOT EXISTS orden SMALLINT NOT NULL DEFAULT 0;

UPDATE imagenes_solicitudes i
SET solicitud_id = s.id
FROM solicitudes s
WHERE s.imagen_id = i.id AND i.solicitud_id IS NULL;

DELETE FROM imagenes_solicitudes WHERE solicitud_id IS NULL;

ALTER TABLE imagenes_solicitudes
    ALTER COLUMN solicitud_id SET NOT NULL;

ALTER TABLE imagenes_solicitudes
    DROP CONSTRAINT IF EXISTS imagenes_solicitudes_solicitud_id_fkey;
ALTER TABLE imagenes_solicitudes
    ADD CONSTRAINT imagenes_solicitudes_solicitud_id_fkey
    FOREIGN KEY (solicitud_id) REFERENCES solicitudes (id) ON DELETE CASCADE;

CREATE INDEX IF NOT EXISTS idx_imagenes_solicitudes_solicitud
    ON imagenes_solicitudes (solicitud_id, orden);

-- ── Ofertas ────────────────────────────────────────────────
ALTER TABLE imagenes_oferta
    ADD COLUMN IF NOT EXISTS oferta_id INTEGER,
    ADD COLUMN IF NOT EXISTS orden SMALLINT NOT NULL DEFAULT 0;

UPDATE imagenes_oferta i
SET oferta_id = o.id
FROM ofertas o
WHERE o.imagen_id = i.id AND i.oferta_id IS NULL;

DELETE FROM imagenes_oferta WHERE oferta_id IS NULL;

ALTER TABLE imagenes_oferta
    ALTER COLUMN oferta_id SET NOT NULL;

ALTER TABLE imagenes_oferta
    DROP CONSTRAINT IF EXISTS imagenes_oferta_oferta_id_fkey;
ALTER TABLE imagenes_oferta
    ADD CONSTRAINT imagenes_oferta_oferta_id_fkey
    FOREIGN KEY (oferta_id) REFERENCES ofertas (id) ON DELETE CASCADE;

CREATE INDEX IF NOT EXISTS idx_imagenes_oferta_oferta
    ON imagenes_oferta (oferta_id, orden);

COMMENT ON COLUMN solicitudes.imagen_id IS
    'Foto de portada del pedido. El resto cuelga de imagenes_solicitudes.solicitud_id.';
COMMENT ON COLUMN imagenes_solicitudes.orden IS
    'Posición elegida por el cliente. La portada es la de orden más bajo.';

COMMIT;
