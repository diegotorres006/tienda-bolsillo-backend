-- ============================================================
-- MIGRACIÓN 094 - Traspaso de una Oferta ya activa
-- ============================================================
-- Fase 4 (HU-2c), escenario alternativo de la Brecha 7: hasta ahora solo
-- se podía trasladar la Solicitud antes de ofertar. Esto agrega la
-- posibilidad de trasladar una Oferta que el local origen ya envió,
-- siempre que siga en estado ACTIVO -- mismo criterio de "modificable
-- solo antes de aceptar" que ya usa `offer_service.py::update_offer`.
--
-- `oferta_id` es opcional: NULL sigue significando "traspaso de la
-- Solicitud, todavía sin ofertar" (el caso ya existente); con valor,
-- el `ack` reasigna `ofertas.local_id` al destino en vez de solo abrir
-- la bandeja del destino.
--
-- Es re-ejecutable: la columna usa IF NOT EXISTS.
-- ============================================================

BEGIN;

ALTER TABLE traspasos_solicitud
    ADD COLUMN IF NOT EXISTS oferta_id INTEGER REFERENCES ofertas (id) ON DELETE CASCADE;

COMMENT ON COLUMN traspasos_solicitud.oferta_id IS
    'NULL = traspaso de la Solicitud sin ofertar. Con valor, el ack reasigna ofertas.local_id al destino.';

COMMIT;
