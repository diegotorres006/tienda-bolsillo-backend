-- ============================================================
-- MIGRACIÓN 106 - Índices únicos parciales anti-carrera (multi-dispositivo)
-- ============================================================
-- Habilitar 3 sesiones concurrentes por cuenta (ver migración 105) vuelve
-- cotidianas carreras que antes eran solo teóricas (doble-tap): dos
-- operarios del mismo negocio, o dos personas con la misma cuenta de
-- cliente, actuando a la vez desde dos dispositivos reales.
--
-- El código ya valida esto (ver offer_service.create_offer,
-- request_service.accept_offer, transaccion_service.create), pero como
-- SELECT-then-INSERT/UPDATE sin lock: dos requests concurrentes pueden
-- pasar ambos el chequeo antes de que cualquiera confirme. Estos índices
-- son la red de seguridad a nivel de dato -- el código sigue siendo la
-- primera línea (con mejores mensajes de error), esto blinda el invariante
-- aunque un camino de código nuevo se olvide de chequearlo.
--
-- 1) Como mucho UNA oferta "ganadora" (reservada o más adelante en el
--    proceso) por solicitud -- si dos aceptaciones concurrentes pasan el
--    chequeo en la app, la segunda UPDATE/INSERT que intente dejar dos
--    ofertas en este conjunto para la misma solicitud choca acá.
-- 2) Un proveedor no puede tener dos ofertas "vivas" para la misma
--    solicitud -- ya validado en create_offer, pero sin constraint.
-- 3) `transacciones.orden_id` -- refuerza el unique=True que ya declara el
--    modelo (probablemente ya existe desde la creación de la tabla, previa
--    a este directorio de migraciones; CREATE UNIQUE INDEX IF NOT EXISTS
--    es inofensivo si ya está cubierto por otro nombre).
--
-- IMPORTANTE: antes de correr esto en una base con datos reales, verificar
-- que no haya violaciones ya existentes (una carrera vieja pudo haber
-- dejado datos inconsistentes). Si el CREATE UNIQUE INDEX falla, correr:
--
--   SELECT solicitud_id, count(*) FROM ofertas
--    WHERE estado = ANY (ARRAY['RESERVADA','ACEPTADA','EN_PROCESO','COMPLETADA']::estado_oferta_enum[])
--    GROUP BY solicitud_id HAVING count(*) > 1;
--
--   SELECT proveedor_id, solicitud_id, count(*) FROM ofertas
--    WHERE estado = ANY (ARRAY['ACTIVO','RESERVADA','EN_ESPERA','ACEPTADA','EN_PROCESO','COMPLETADA']::estado_oferta_enum[])
--    GROUP BY proveedor_id, solicitud_id HAVING count(*) > 1;
--
-- y resolver manualmente las filas encontradas antes de reintentar.
--
-- Es re-ejecutable: usa IF NOT EXISTS.
-- ============================================================

BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS uq_ofertas_solicitud_ganadora
    ON ofertas (solicitud_id)
    WHERE estado = ANY (ARRAY['RESERVADA','ACEPTADA','EN_PROCESO','COMPLETADA']::estado_oferta_enum[]);

CREATE UNIQUE INDEX IF NOT EXISTS uq_ofertas_proveedor_solicitud_viva
    ON ofertas (proveedor_id, solicitud_id)
    WHERE estado = ANY (ARRAY['ACTIVO','RESERVADA','EN_ESPERA','ACEPTADA','EN_PROCESO','COMPLETADA']::estado_oferta_enum[]);

CREATE UNIQUE INDEX IF NOT EXISTS uq_transacciones_orden_id
    ON transacciones (orden_id)
    WHERE orden_id IS NOT NULL;

COMMENT ON INDEX uq_ofertas_solicitud_ganadora IS
    'A lo sumo una oferta "ganadora" (reservada en adelante) por solicitud -- red de seguridad contra dos aceptaciones concurrentes de la misma cuenta de cliente.';
COMMENT ON INDEX uq_ofertas_proveedor_solicitud_viva IS
    'Un proveedor no puede tener dos ofertas vivas para la misma solicitud -- red de seguridad contra dos operarios enviando la misma oferta a la vez.';
COMMENT ON INDEX uq_transacciones_orden_id IS
    'Un pedido tiene a lo sumo un comprobante -- red de seguridad contra dos comprobantes concurrentes de la misma cuenta de cliente.';

COMMIT;
