-- ============================================================
-- MIGRACIÓN 089 - Evidencia flexible de oferta (foto, PDF o texto)
-- ============================================================
-- Hasta ahora la única evidencia posible de una oferta era una foto,
-- obligatoria en el cliente aunque el backend nunca la exigiera. Los
-- negocios con proceso de facturación formal (madurez 3+) ya generan una
-- proforma en PDF con el desglose completo -- pedirles que además
-- fotografíen la oferta duplica trabajo que ya hicieron en otro sistema.
-- Los negocios pequeños sin proforma, en cambio, prefieren escribir en
-- una línea lo que tienen antes que tomarse una foto.
--
-- La oferta gana dos mecanismos de evidencia opcionales, además de la foto
-- que ya existía: una descripción libre y una proforma en PDF. Los tres son
-- independientes y acumulables -- el servicio exige al menos uno, no un
-- mecanismo fijo. El PDF se guarda en bytea igual que las fotos
-- (imagenes_oferta), no en disco: mismo patrón, misma forma de servirlo.
--
-- Es re-ejecutable: la columna usa IF NOT EXISTS y la tabla usa
-- CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

ALTER TABLE ofertas
    ADD COLUMN IF NOT EXISTS descripcion_evidencia TEXT;

COMMENT ON COLUMN ofertas.descripcion_evidencia IS
    'Descripción libre de lo que el proveedor ofrece, alternativa a la foto o la proforma cuando el negocio no maneja ninguna de las dos.';

CREATE TABLE IF NOT EXISTS proformas_oferta (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    oferta_id INTEGER NOT NULL UNIQUE
        REFERENCES ofertas (id) ON DELETE CASCADE,
    contenido_pdf BYTEA NOT NULL,
    mime_type VARCHAR(30) NOT NULL DEFAULT 'application/pdf',
    nombre_archivo VARCHAR(255) NOT NULL,
    tamano_bytes INTEGER NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT now()
);

COMMENT ON TABLE proformas_oferta IS
    'Proforma en PDF adjunta a una oferta, una por oferta. El precio que se cobra sigue siendo ofertas.total -- esto es respaldo documental, no fuente de cálculo.';

COMMIT;
