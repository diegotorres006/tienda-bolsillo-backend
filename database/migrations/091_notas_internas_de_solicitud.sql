-- ============================================================
-- MIGRACIÓN 091 - Notas internas ancladas a la Solicitud
-- ============================================================
-- Fase 3 (HU-2b) del plan de matriz/sucursales: reemplaza la idea original
-- de un "chat grupal" permanente por un hilo de notas por Solicitud,
-- visible solo para la red de proveedor (dueño + sucursales), invisible
-- para el cliente. Mismo patrón que las "notas internas" de herramientas
-- de atención (Zendesk/Intercom): coordinación de equipo separada de la
-- conversación con el cliente.
--
-- `proveedor_id` va en cada nota porque la misma Solicitud puede estar en
-- el radio de varias redes de proveedor a la vez, cada una con su propio
-- hilo independiente -- la visibilidad filtra por (solicitud_id,
-- proveedor_id), nunca solo por solicitud_id.
--
-- Es re-ejecutable: la tabla usa CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS notas_internas_solicitud (
    id SERIAL PRIMARY KEY,
    solicitud_id INTEGER NOT NULL REFERENCES solicitudes (id) ON DELETE CASCADE,
    proveedor_id INTEGER NOT NULL REFERENCES proveedores (id) ON DELETE CASCADE,
    usuario_id INTEGER NOT NULL REFERENCES usuarios (id),
    local_id INTEGER REFERENCES locales_proveedor (id),
    mensaje TEXT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notas_internas_solicitud_hilo
    ON notas_internas_solicitud (solicitud_id, proveedor_id, created_at);

COMMENT ON TABLE notas_internas_solicitud IS
    'Hilo de coordinación interna de una red de proveedor sobre una Solicitud, invisible para el cliente.';

COMMIT;
