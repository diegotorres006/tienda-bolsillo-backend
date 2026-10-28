-- ============================================================
-- MIGRACIÓN 102 - Reclamo de "Crear oferta" por proveedor (no global)
-- ============================================================
-- Bug crítico: Solicitud.reclamada_por_local_id/reclamada_expira_en son
-- UNA sola casilla por pedido -- solo pueden recordar el reclamo de UN
-- negocio a la vez, sin importar de quién sea. Antes eso bloqueaba con 409
-- a CUALQUIER proveedor que intentara abrir "Crear oferta" mientras otro
-- (sin ninguna relación) ya lo tuviera reclamado -- el primero en reclamar
-- se quedaba con el pedido, dejando a todos los demás sin poder ofertar.
--
-- Esta tabla le da a cada proveedor su propio cupo de reclamo sobre el
-- mismo pedido (UNIQUE por solicitud_id + proveedor_id): dos negocios sin
-- relación pueden reclamar y ofertar en paralelo sin pisarse, y dos
-- sucursales del MISMO negocio (mismo proveedor_id) siguen bloqueándose
-- entre sí como corresponde.
--
-- Las columnas viejas en `solicitudes` NO se tocan ni se eliminan:
-- traspaso_service.py (Fase 4, cadena de escalamiento) las sigue usando
-- para lo suyo -- "a qué local le toca el turno" -- que es un concepto
-- relacionado pero distinto al de "quién está armando una oferta ahora
-- mismo". RequestService.reclamar_solicitud pasa a leerlas solo en modo
-- lectura (para respetar un traspaso en curso hacia una sucursal propia)
-- y a escribir exclusivamente en esta tabla nueva.
--
-- Es re-ejecutable: CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS reclamos_solicitud (
    id SERIAL PRIMARY KEY,
    solicitud_id INTEGER NOT NULL REFERENCES solicitudes (id) ON DELETE CASCADE,
    proveedor_id INTEGER NOT NULL REFERENCES proveedores (id) ON DELETE CASCADE,
    local_id INTEGER NOT NULL REFERENCES locales_proveedor (id),
    expira_en TIMESTAMP NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now(),
    CONSTRAINT uq_reclamos_solicitud_proveedor UNIQUE (solicitud_id, proveedor_id)
);

CREATE INDEX IF NOT EXISTS idx_reclamos_solicitud_vigentes
    ON reclamos_solicitud (solicitud_id, expira_en);

COMMENT ON TABLE reclamos_solicitud IS
    'Reclamo de "estoy armando una oferta" sobre una Solicitud, uno por proveedor (no global): evita que dos sucursales del mismo negocio dupliquen trabajo, sin bloquear a negocios sin relación entre sí.';

COMMIT;
