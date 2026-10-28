-- ============================================================
-- MIGRACIÓN 088 - Las imágenes del chat también dejan el base64
-- ============================================================
-- El chat quedó fuera de la 085 porque no era un cambio de columna sino de
-- protocolo: la imagen viaja incrustada dentro del mensaje, por REST y por
-- WebSocket, así que sacarla de ahí obliga a cambiar la forma del payload y
-- no solo cómo se guarda.
--

-- propio código ya lo reconocía con un _serialize_mensaje_light que las
-- omitía en los listados; a partir de acá la imagen se pide por mensaje y esa
-- variante deja de hacer falta.
--
-- El CHECK cambia junto con la columna: seguía exigiendo "texto o imagen",
-- pero nombrando la columna vieja.
--
-- Es re-ejecutable: si imagen_base64 ya no está, esta migración ya corrió y
-- el bloque de conversión se omite en vez de fallar contra una columna que se
-- eliminó a propósito.
--
-- Es irreversible, igual que la 086. La conversión verifica que no quede
-- ningún mensaje con imagen sin convertir ANTES de soltar la columna, así que
-- si algo no cuadra la transacción aborta y no se pierde nada.
-- ============================================================

BEGIN;

ALTER TABLE mensajes ADD COLUMN IF NOT EXISTS imagen BYTEA;
ALTER TABLE mensajes ADD COLUMN IF NOT EXISTS imagen_mime VARCHAR(30);

DO $$
DECLARE
    sin_convertir bigint;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'mensajes' AND column_name = 'imagen_base64'
    ) THEN
        RAISE NOTICE 'Los mensajes ya están en binario, no hay nada que convertir.';
        RETURN;
    END IF;

    -- Los bytes y su MIME se escriben juntos: separarlos obligaba a filtrar
    -- la detección por "imagen_mime IS NULL", que se rompe en cuanto la
    -- columna ya tiene DEFAULT.
    --
    -- Parte del código mandaba la imagen con prefijo data: y parte sin él.
    UPDATE mensajes AS m
    SET imagen = d.bin,
        imagen_mime = CASE
            WHEN substring(d.bin from 1 for 3) = '\xffd8ff'::bytea THEN 'image/jpeg'
            WHEN substring(d.bin from 1 for 8) = '\x89504e470d0a1a0a'::bytea THEN 'image/png'
            WHEN substring(d.bin from 1 for 6) IN ('\x474946383761'::bytea,
                                                   '\x474946383961'::bytea) THEN 'image/gif'
            WHEN substring(d.bin from 1 for 2) = '\x424d'::bytea THEN 'image/bmp'
            ELSE 'application/octet-stream'
        END
    FROM (
        SELECT id, decode(
                   CASE WHEN imagen_base64 LIKE 'data:%'
                        THEN split_part(imagen_base64, ',', 2)
                        ELSE imagen_base64 END,
                   'base64') AS bin
        FROM mensajes
        WHERE imagen IS NULL AND imagen_base64 IS NOT NULL
    ) AS d
    WHERE m.id = d.id;

    SELECT count(*) FROM mensajes
    WHERE imagen_base64 IS NOT NULL AND imagen IS NULL
    INTO sin_convertir;

    IF sin_convertir > 0 THEN
        RAISE EXCEPTION
            'Quedan % mensaje(s) con imagen sin convertir a binario.', sin_convertir;
    END IF;

    ALTER TABLE mensajes DROP COLUMN imagen_base64;
END $$;

ALTER TABLE mensajes DROP CONSTRAINT IF EXISTS chk_mensaje_tiene_contenido;
ALTER TABLE mensajes
    ADD CONSTRAINT chk_mensaje_tiene_contenido
    CHECK (contenido IS NOT NULL OR imagen IS NOT NULL);

ALTER TABLE mensajes
    ALTER COLUMN imagen_mime SET DEFAULT 'image/jpeg';

COMMENT ON COLUMN mensajes.imagen IS
    'Bytes de la imagen del mensaje. Se sirven en GET /chat/mensajes/{id}/imagen, no dentro del mensaje.';

COMMIT;
