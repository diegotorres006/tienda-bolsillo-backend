-- =============================================================================
-- MIGRACION 058 - RESOLUCION DE DISPUTAS
-- =============================================================================
-- La migracion 057 dejo que el cliente abriera un reclamo, pero nadie podia
-- cerrarlo: un pedido en disputa se quedaba ahi para siempre. Ahora tiene tres
-- salidas, ninguna silenciosa:
--
--   1. El cliente retira su reclamo -> vuelve a ENTREGADA con ventana nueva.
--   2. Soporte resuelve a favor del proveedor -> COMPLETADA.
--   3. Soporte resuelve a favor del cliente -> CANCELADA y queda registrada
--      la obligacion de reembolso.
--
-- El reembolso se REGISTRA, no se ejecuta: sin custodia del dinero la
-- plataforma no puede devolverlo por su cuenta. Dejarlo anotado y visible es
-- lo maximo que se puede prometer hoy, y es la base sobre la que se apoyara
-- el escrow cuando exista.
-- =============================================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'resolucion_disputa_enum') THEN
        CREATE TYPE resolucion_disputa_enum AS ENUM ('CLIENTE', 'PROVEEDOR');
    END IF;
END $$;

ALTER TABLE entregas
    ADD COLUMN IF NOT EXISTS disputa_a_favor resolucion_disputa_enum NULL,
    ADD COLUMN IF NOT EXISTS resolucion_disputa TEXT NULL,
    ADD COLUMN IF NOT EXISTS fecha_resolucion_disputa TIMESTAMP NULL,
    ADD COLUMN IF NOT EXISTS resuelta_por_usuario_id INTEGER NULL REFERENCES usuarios(id),
    ADD COLUMN IF NOT EXISTS requiere_reembolso BOOLEAN NOT NULL DEFAULT FALSE;

-- Cola de trabajo de soporte: los reclamos abiertos y los reembolsos que
-- quedaron pendientes de ejecutar.
CREATE INDEX IF NOT EXISTS idx_entregas_reembolso_pendiente
    ON entregas (requiere_reembolso)
    WHERE requiere_reembolso IS TRUE;

COMMIT;
