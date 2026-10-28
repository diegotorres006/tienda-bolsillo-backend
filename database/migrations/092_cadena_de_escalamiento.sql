-- ============================================================
-- MIGRACIÓN 092 - Cadena de escalamiento de traspasos
-- ============================================================
-- Fase 4 (HU-2c) del plan de matriz/sucursales: cuando un local traslada un
-- pedido y el destino no confirma a tiempo, el sistema necesita saber a
-- cuál local proponérselo después. Esta tabla es el orden configurable por
-- el dueño (inspirado en las escalation policies de PagerDuty/Opsgenie).
--
-- No hace falta backfillear filas para las redes existentes: si un
-- proveedor no tiene ninguna, el servicio deriva un orden por defecto
-- (alta de las sucursales, matriz al final) sin depender de esta tabla.
--
-- Es re-ejecutable: la tabla usa CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS cadena_escalamiento (
    id SERIAL PRIMARY KEY,
    proveedor_id INTEGER NOT NULL REFERENCES proveedores (id) ON DELETE CASCADE,
    local_id INTEGER NOT NULL REFERENCES locales_proveedor (id) ON DELETE CASCADE,
    orden INTEGER NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    UNIQUE (proveedor_id, local_id),
    UNIQUE (proveedor_id, orden)
);

COMMENT ON TABLE cadena_escalamiento IS
    'Orden en el que un traspaso sin confirmar avanza de local en local dentro de la misma red. Editable por el dueño.';

COMMIT;
