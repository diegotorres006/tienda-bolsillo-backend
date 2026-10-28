-- ============================================================
-- MIGRACIÓN 113 - Bloquear con una transacción en curso deja un caso
-- ============================================================
-- Bloquear a alguien en medio de un pago o una entrega sin cerrar no puede
-- ser una salida silenciosa: el proveedor que cobró y bloquea al cliente, o
-- quien bloquea para cortar un reclamo, dejaba a la contraparte sin canal y
-- a soporte sin enterarse (ver documentacion/Bloque 5 - Comunicacion y
-- Logistica/hu_bloqueo_no_evade_transaccion_activa.md).
--
-- El caso reusa `reportes_usuario` (la cola que ya lee la mesa de ayuda en
-- GET /moderacion/reportes) en vez de abrir una tabla nueva:
--   - `transaccion_id`: la transacción que estaba en curso al bloquear, para
--     que soporte llegue al pedido sin reconstruirlo desde la conversación.
--   - `origen`: 'REPORTE' (alguien reportó a mano) o 'BLOQUEO_EN_TRANSACCION'
--     (el sistema lo generó porque se bloqueó con una transacción en curso).
--
-- No se toca `transacciones.requiere_soporte`: esa bandera alimenta
-- GET /soporte/casos con motivos de pago ("se agotaron los intentos de
-- comprobante") que no describirían este caso.
--
-- Es re-ejecutable.
-- ============================================================

BEGIN;

ALTER TABLE reportes_usuario
    ADD COLUMN IF NOT EXISTS transaccion_id INTEGER
        REFERENCES transacciones (id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS origen VARCHAR(30) NOT NULL DEFAULT 'REPORTE';

ALTER TABLE reportes_usuario DROP CONSTRAINT IF EXISTS chk_reporte_origen;
ALTER TABLE reportes_usuario
    ADD CONSTRAINT chk_reporte_origen
    CHECK (origen IN ('REPORTE', 'BLOQUEO_EN_TRANSACCION'));

CREATE INDEX IF NOT EXISTS idx_reportes_usuario_transaccion
    ON reportes_usuario (transaccion_id)
    WHERE transaccion_id IS NOT NULL;

COMMENT ON COLUMN reportes_usuario.origen IS
    'REPORTE: reportado a mano por un usuario. BLOQUEO_EN_TRANSACCION: generado al bloquear con una transacción PENDIENTE o una entrega sin cerrar de por medio.';

COMMIT;
