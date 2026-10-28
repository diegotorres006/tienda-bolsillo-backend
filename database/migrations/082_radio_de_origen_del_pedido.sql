-- ============================================================
-- MIGRACIÓN 082 - El pedido recuerda con qué radio arrancó
-- ============================================================
-- republicar_solicitud devolvía el radio al valor de parametros_sistema, no
-- al que traía el pedido. Con el descubrimiento progresivo esto no se podía
-- deducir de la fila: todo pedido vivo llega al tope de 15 km en 25 minutos,
-- así que cuando expira su radio_busqueda_km ya no dice nada sobre con qué
-- radio se publicó.
--
-- Reconstruirlo restando radio_ampliado_veces * incremento tampoco sirve: el
-- incremento es un parámetro editable desde el admin, y basta que alguien lo
-- cambie una vez para que la cuenta dé cualquier cosa hacia atrás. Por eso
-- se guarda el dato en vez de derivarlo.
--
-- Nullable a propósito y sin backfill: de los pedidos que ya existen no
-- sabemos con qué radio se publicaron (era el parámetro vigente ese día, que
-- pudo cambiar). NULL significa "no consta" y republicar cae al parámetro,
-- que es exactamente lo que hace hoy. Estampar el valor actual sería inventar
-- un dato histórico que nadie registró.
-- ============================================================

BEGIN;

ALTER TABLE solicitudes
    ADD COLUMN IF NOT EXISTS radio_busqueda_inicial_km DECIMAL(5, 2);

COMMENT ON COLUMN solicitudes.radio_busqueda_inicial_km IS
    'Radio con el que se publicó el pedido. Republicar lo restaura; NULL = no consta (pedidos anteriores a la migración 082), y entonces gobierna el parámetro radio_busqueda_km.';

COMMIT;
