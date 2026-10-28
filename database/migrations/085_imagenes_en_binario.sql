-- ============================================================
-- MIGRACIÓN 085 - Las imágenes dejan de guardarse como base64
-- ============================================================
-- Las cinco tablas de imágenes guardan TEXT con base64. Eso cuesta un 33%
-- extra de bytes sobre el binario, en la fila y otra vez en cada respuesta,
-- y obliga a que toda imagen viaje dentro de un JSON: no se puede cachear
-- por HTTP ni servir con su Content-Type.
--
-- El repo ya hizo este movimiento una vez: la migración 028 pasó
-- documentos.contenido_pdf a BYTEA, y api/v1/identity_updates.py sirve ese
-- binario con Response(media_type=...). Esta migración aplica lo mismo al
-- resto.
--
-- mime_type se deduce de los magic bytes en vez de asumir JPEG, porque en la
-- base conviven PNG (lo que mandaba la app) y JPEG. Se escribe en la misma
-- sentencia que los bytes, para que no dependa del orden en que se fije el
-- DEFAULT. Ese DEFAULT es JPEG y para las filas nuevas es correcto por
-- construcción: desde la 084 el cliente comprime todo a JPEG.
--
-- La columna contenido_base64 NO se elimina acá: queda nullable para poder
-- comparar y volver atrás si algo no cuadra. El DROP va en la 086, igual que
-- la 043 dejó el enum legado para que lo soltara la 044.
--
-- Es re-ejecutable: las tablas que ya pasaron por la 086 (y por lo tanto no
-- tienen contenido_base64) se omiten en vez de fallar.
--
-- Si el decode falla, hay una fila con base64 corrupto. Para encontrarla:
--   SELECT id FROM <tabla>
--   WHERE contenido_base64 !~ '^[A-Za-z0-9+/=[:space:]]*$';
-- ============================================================

BEGIN;

DO $$
DECLARE
    tabla text;
    tablas text[] := ARRAY[
        'imagenes',
        'imagenes_solicitudes',
        'imagenes_oferta',
        'imagenes_transferencias_bancarias',
        'banners_publicidad'
    ];
BEGIN
    FOREACH tabla IN ARRAY tablas
    LOOP
        -- Si contenido_base64 ya no está, esta tabla pasó por la 086 y no hay
        -- nada que convertir. Sin esto, re-ejecutar la 085 sobre una base ya
        -- migrada revienta con "column contenido_base64 does not exist".
        IF NOT EXISTS (
            SELECT 1 FROM information_schema.columns
            WHERE table_name = tabla AND column_name = 'contenido_base64'
        ) THEN
            RAISE NOTICE 'Tabla % ya convertida a binario, se omite.', tabla;
            CONTINUE;
        END IF;

        EXECUTE format(
            'ALTER TABLE %I ADD COLUMN IF NOT EXISTS contenido BYTEA', tabla);
        EXECUTE format(
            'ALTER TABLE %I ADD COLUMN IF NOT EXISTS mime_type VARCHAR(30)', tabla);

        -- Los bytes y su MIME se escriben en la MISMA sentencia. Separarlos
        -- obligaba a filtrar la detección por "mime_type IS NULL", y eso se
        -- rompe en cuanto la columna ya tiene el DEFAULT puesto: las filas
        -- nuevas quedaban marcadas JPEG sin mirarlas.
        --
        -- Parte del código de la app manda la imagen con prefijo data: y parte
        -- sin él, así que lo guardado no es homogéneo.
        EXECUTE format(
            'UPDATE %I AS t
             SET contenido = d.bin,
                 mime_type = CASE
                     WHEN substring(d.bin from 1 for 3) = ''\xffd8ff''::bytea
                         THEN ''image/jpeg''
                     WHEN substring(d.bin from 1 for 8) = ''\x89504e470d0a1a0a''::bytea
                         THEN ''image/png''
                     WHEN substring(d.bin from 1 for 6) IN (''\x474946383761''::bytea,
                                                            ''\x474946383961''::bytea)
                         THEN ''image/gif''
                     WHEN substring(d.bin from 1 for 2) = ''\x424d''::bytea
                         THEN ''image/bmp''
                     ELSE ''application/octet-stream''
                 END
             FROM (
                 SELECT id, decode(
                            CASE WHEN contenido_base64 LIKE ''data:%%''
                                 THEN split_part(contenido_base64, '','', 2)
                                 ELSE contenido_base64 END,
                            ''base64'') AS bin
                 FROM %I
                 WHERE contenido IS NULL AND contenido_base64 IS NOT NULL
             ) AS d
             WHERE t.id = d.id', tabla, tabla);

        EXECUTE format(
            'ALTER TABLE %I ALTER COLUMN mime_type SET DEFAULT ''image/jpeg''', tabla);
        EXECUTE format(
            'ALTER TABLE %I ALTER COLUMN contenido_base64 DROP NOT NULL', tabla);
    END LOOP;
END $$;

COMMENT ON COLUMN imagenes.contenido IS
    'Bytes de la imagen. Reemplaza a contenido_base64, que la 086 elimina.';
COMMENT ON COLUMN imagenes.mime_type IS
    'Content-Type con el que se sirve la imagen, deducido de sus magic bytes.';

COMMIT;
