-- ============================================================
-- MIGRACIÓN 078 - La ubicación del pedido deja de ser el GPS del teléfono
-- ============================================================
-- Hasta ahora el epicentro de un pedido eran las coordenadas que devolvía
-- Geolocator en el momento de publicar. Eso convertía "dónde estoy parado"
-- en "a dónde quiero que me entreguen", que no es lo mismo: un cliente de
-- Guayaquil de viaje en Cuenca publicaba un pedido anclado a Cuenca y
-- recibía ofertas que ningún negocio podía cumplir al volver a su casa.
--
-- Peor: la solicitud ya guardaba una dirección de entrega escrita
-- (cliente_direccion_id) que nadie cruzaba contra esas coordenadas. El
-- snapshot de destino de la entrega mezclaba las dos -- el pin del mapa
-- apuntaba a una ciudad y el texto de la dirección a otra, en la misma
-- fila de entregas.direccion_entrega.
--
-- A partir de acá la ubicación es explícita: el cliente la marca en el
-- mapa (el mismo selector que ya usa el proveedor para su local) y la
-- acompaña de una referencia obligatoria. El GPS pasa a ser solo la
-- posición inicial sugerida del mapa.
--
-- Dos entidades con roles distintos, para que editar la libreta no
-- reubique pedidos ya publicados:
--   clientes_direcciones -> libreta: se guarda y precarga.
--   solicitudes          -> snapshot: lo que vale para ESE pedido.
--
-- Provincia/cantón/parroquia dejan de pedírsele al cliente: la coordenada
-- ya las determina. Se conservan como columnas nullable porque se van a
-- rellenar por reverse geocoding en segundo plano (best-effort). Del lado
-- del proveedor siguen siendo obligatorias: un local es fijo y se
-- registra una sola vez.
--
-- referencia sigue NOT NULL en la libreta y pasa a ser obligatoria en el
-- pedido: sin calle ni número, el pin más ese texto es todo lo que tiene
-- la entrega para los últimos 50 metros.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1) Libreta del cliente: gana coordenadas, suelta la jerarquía DPA
-- ------------------------------------------------------------

ALTER TABLE clientes_direcciones
    ADD COLUMN IF NOT EXISTS latitud NUMERIC(10, 8),
    ADD COLUMN IF NOT EXISTS longitud NUMERIC(11, 8);

ALTER TABLE clientes_direcciones ALTER COLUMN provincia_id DROP NOT NULL;
ALTER TABLE clientes_direcciones ALTER COLUMN canton_id DROP NOT NULL;
ALTER TABLE clientes_direcciones ALTER COLUMN parroquia_id DROP NOT NULL;
ALTER TABLE clientes_direcciones ALTER COLUMN calle_principal DROP NOT NULL;
ALTER TABLE clientes_direcciones ALTER COLUMN calle_secundaria DROP NOT NULL;
ALTER TABLE clientes_direcciones ALTER COLUMN numero_casa DROP NOT NULL;

COMMENT ON COLUMN clientes_direcciones.latitud IS
    'Coordenada marcada por el cliente en el mapa. NULL en direcciones creadas antes de la migración 078: la app pide ubicarlas la primera vez que se usan.';
COMMENT ON COLUMN clientes_direcciones.longitud IS
    'Ver clientes_direcciones.latitud.';
COMMENT ON COLUMN clientes_direcciones.provincia_id IS
    'Derivada de la coordenada por reverse geocoding, no ingresada por el cliente. NULL si el geocoder no resolvió.';
COMMENT ON COLUMN clientes_direcciones.canton_id IS
    'Ver clientes_direcciones.provincia_id.';
COMMENT ON COLUMN clientes_direcciones.parroquia_id IS
    'Ver clientes_direcciones.provincia_id.';

-- ------------------------------------------------------------
-- 2) Snapshot en el pedido
-- ------------------------------------------------------------
-- solicitudes.latitud/longitud ya existen y ya son NOT NULL: lo que
-- cambia es quién las llena (el mapa, no el GPS), así que no se tocan.

ALTER TABLE solicitudes
    ADD COLUMN IF NOT EXISTS referencia_entrega TEXT,
    ADD COLUMN IF NOT EXISTS calle_principal VARCHAR(150),
    ADD COLUMN IF NOT EXISTS calle_secundaria VARCHAR(150),
    ADD COLUMN IF NOT EXISTS numero_casa VARCHAR(20),
    ADD COLUMN IF NOT EXISTS canton_id INTEGER;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'fk_solicitudes_canton'
    ) THEN
        ALTER TABLE solicitudes
            ADD CONSTRAINT fk_solicitudes_canton
            FOREIGN KEY (canton_id) REFERENCES cantones (id);
    END IF;
END
$$;

CREATE INDEX IF NOT EXISTS idx_solicitudes_canton_id
    ON solicitudes (canton_id)
    WHERE canton_id IS NOT NULL;

COMMENT ON COLUMN solicitudes.referencia_entrega IS
    'Detalle en texto libre para encontrar el punto exacto. Obligatoria en pedidos nuevos; NULL solo en los anteriores a la migración 078 que no tenían dirección vinculada de dónde copiarla.';
COMMENT ON COLUMN solicitudes.canton_id IS
    'Cantón derivado de la coordenada del pedido por reverse geocoding. Sirve para segmentar por territorio (expansión, reportes) sin pedirle nada al cliente.';

-- ------------------------------------------------------------
-- 3) Backfill del snapshot
-- ------------------------------------------------------------
-- Los pedidos que ya apuntaban a una dirección de la libreta copian de
-- ahí su referencia y sus calles. Los que no tenían dirección vinculada
-- quedan en NULL: no hay dato que inventar, y son pedidos históricos que
-- ya no se van a entregar.

UPDATE solicitudes s
SET referencia_entrega = cd.referencia,
    calle_principal = cd.calle_principal,
    calle_secundaria = cd.calle_secundaria,
    numero_casa = cd.numero_casa
FROM clientes_direcciones cd
WHERE s.cliente_direccion_id = cd.id
  AND s.referencia_entrega IS NULL;

COMMIT;
