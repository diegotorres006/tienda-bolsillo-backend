-- =============================================================================
-- MIGRACION 057 - ENTREGA CON PRUEBA Y VENTANA DE DISPUTA
-- =============================================================================
-- El cierre de la entrega deja de depender de que el cliente se acuerde de
-- confirmar. Ahora la cierra el proveedor ingresando el codigo que el cliente
-- le muestra: quien entrega tiene que probar que estuvo frente a quien recibe,
-- y ademas es quien tiene motivo para cerrar (su venta completada).
--
-- Dos estados nuevos separan "se entrego" de "se cerro":
--   ENTREGADA  -> hay entrega registrada y corre la ventana de disputa
--   EN_DISPUTA -> el cliente reclamo; congela el cierre automatico
--   COMPLETADA -> cerrada definitivamente (sin vuelta atras)
--
-- Sin codigo no hay prueba, solo declaracion del proveedor: esas entregas
-- tienen una ventana mas larga y NO se cierran solas, porque nadie confirmo
-- del otro lado. Es la diferencia entre evidencia y palabra.
-- =============================================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'estado_entrega_enum' AND e.enumlabel = 'ENTREGADA'
    ) THEN
        ALTER TYPE estado_entrega_enum ADD VALUE 'ENTREGADA';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_enum e
        JOIN pg_type t ON t.oid = e.enumtypid
        WHERE t.typname = 'estado_entrega_enum' AND e.enumlabel = 'EN_DISPUTA'
    ) THEN
        ALTER TYPE estado_entrega_enum ADD VALUE 'EN_DISPUTA';
    END IF;
END $$;

ALTER TABLE entregas
    ADD COLUMN IF NOT EXISTS confirmada_con_codigo BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS fecha_cierre_ventana TIMESTAMP NULL,
    ADD COLUMN IF NOT EXISTS motivo_disputa TEXT NULL;

CREATE INDEX IF NOT EXISTS idx_entregas_cierre_ventana
    ON entregas (fecha_cierre_ventana)
    WHERE fecha_cierre_ventana IS NOT NULL;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'entrega_ventana_disputa_horas',
        '48'::jsonb,
        'Horas que tiene el cliente para reclamar tras una entrega probada con codigo, antes de que el pedido se cierre solo'
    ),
    (
        'entrega_ventana_sin_prueba_horas',
        '96'::jsonb,
        'Horas de espera cuando la entrega se registro sin codigo (solo declaracion del proveedor). Estas entregas no se cierran solas: requieren accion del cliente o de soporte'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
