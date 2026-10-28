-- ============================================================
-- MIGRACIÓN 086 - Soltar las columnas base64 que reemplazó la 085
-- ============================================================
-- La 085 convirtió las cinco tablas de imágenes a BYTEA y dejó
-- contenido_base64 en su lugar, nullable, para poder comparar las dos
-- versiones y volver atrás. Esta la elimina y cierra el esquema, igual que
-- la 044 soltó el enum legado que la 043 había conservado.
--
-- CORRERLA SOLO DESPUÉS de verificar que la 085 convirtió todo. El chequeo
-- de abajo aborta si queda alguna fila con base64 pero sin binario, así que
-- no hace falta acordarse de mirarlo a mano.
--
-- Es irreversible: a partir de acá el base64 original ya no está.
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
    sin_convertir bigint;
BEGIN
    FOREACH tabla IN ARRAY tablas
    LOOP
        EXECUTE format(
            'SELECT count(*) FROM %I WHERE contenido IS NULL', tabla)
            INTO sin_convertir;

        IF sin_convertir > 0 THEN
            RAISE EXCEPTION
                'La tabla % tiene % fila(s) sin convertir a binario. Corré la 085 antes que esta.',
                tabla, sin_convertir;
        END IF;

        EXECUTE format(
            'ALTER TABLE %I ALTER COLUMN contenido SET NOT NULL', tabla);
        EXECUTE format(
            'ALTER TABLE %I ALTER COLUMN mime_type SET NOT NULL', tabla);
        EXECUTE format(
            'ALTER TABLE %I DROP COLUMN IF EXISTS contenido_base64', tabla);
    END LOOP;
END $$;

COMMIT;
