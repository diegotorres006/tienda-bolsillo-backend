-- 115: suscripciones independientes por matriz/sucursal.
-- Aplicar después de 114, con la API detenida y copia de seguridad.
BEGIN;
LOCK TABLE suscripciones, locales_proveedor, historial_pagos IN SHARE ROW EXCLUSIVE MODE;

ALTER TABLE suscripciones ADD COLUMN IF NOT EXISTS local_id INTEGER REFERENCES locales_proveedor(id);
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM suscripciones s WHERE s.local_id IS NULL
               AND NOT EXISTS (SELECT 1 FROM locales_proveedor l WHERE l.proveedor_id=s.proveedor_id)) THEN
        RAISE EXCEPTION 'Hay suscripciones sin local asignable; revisar antes de migrar';
    END IF;
END $$;

-- La suscripción y sus pagos históricos se conservan en la matriz (o primer
-- local si no hay matriz). No se clona un pago Premium a otras sucursales.
UPDATE suscripciones s SET local_id=(
    SELECT l.id FROM locales_proveedor l WHERE l.proveedor_id=s.proveedor_id
    ORDER BY CASE WHEN l.tipo_local='MATRIZ' THEN 0 ELSE 1 END,l.id LIMIT 1
) WHERE s.local_id IS NULL;

DROP INDEX IF EXISTS ux_suscripciones_proveedor_bono;
CREATE UNIQUE INDEX IF NOT EXISTS ux_suscripciones_local ON suscripciones(local_id);

-- Las sucursales que compartían una prueba conservan ese plazo histórico.
-- Si el plan compartido era Premium, quedan sin cobertura pagada: VENCIDA.
-- No se reinicia la prueba ni se cobra nada durante la migración.
INSERT INTO suscripciones(local_id,proveedor_id,plan_id,estado,fecha_inicio,fecha_vencimiento)
SELECT l.id,l.proveedor_id,free.id,
    CASE WHEN plan.tipo='FREEMIUM' THEN s.estado ELSE 'VENCIDA'::estado_suscripcion_enum END,
    CASE WHEN plan.tipo='FREEMIUM' THEN s.fecha_inicio ELSE now() END,
    CASE WHEN plan.tipo='FREEMIUM' THEN s.fecha_vencimiento ELSE now() END
FROM locales_proveedor l
JOIN suscripciones s ON s.proveedor_id=l.proveedor_id
JOIN planes plan ON plan.id=s.plan_id
JOIN planes free ON free.tipo='FREEMIUM'
WHERE NOT EXISTS (SELECT 1 FROM suscripciones own WHERE own.local_id=l.id)
ON CONFLICT(local_id) DO NOTHING;
ALTER TABLE suscripciones ALTER COLUMN local_id SET NOT NULL;

ALTER TABLE bonos_lanzamiento_local ADD COLUMN IF NOT EXISTS premium_bono_aplicado_at TIMESTAMP;
ALTER TABLE historial_pagos
    ADD COLUMN IF NOT EXISTS plan_id INTEGER REFERENCES planes(id),
    ADD COLUMN IF NOT EXISTS duracion_dias INTEGER,
    ADD COLUMN IF NOT EXISTS bono_dias INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS fecha_inicio_periodo_pagado TIMESTAMP,
    ADD COLUMN IF NOT EXISTS fecha_fin_cobertura TIMESTAMP;

-- Los pagos antiguos ya aprobados no conceden de nuevo el bono al reintentar.
UPDATE bonos_lanzamiento_local b SET premium_bono_aplicado_at=paid.first_payment
FROM (
    SELECT s.local_id,MIN(h.created_at) AS first_payment FROM historial_pagos h
    JOIN suscripciones s ON s.id=h.suscripcion_id
    WHERE h.estado_pago='APPROVED' GROUP BY s.local_id
) paid WHERE b.local_id=paid.local_id AND b.premium_bono_aplicado_at IS NULL;

-- No se adivina el plan de un pago pendiente antiguo: el sistema anterior
-- podía cambiar el plan de la suscripción mientras había varios pagos.
-- Esos pagos necesitan revisión; los nuevos guardan plan y duración propios.
COMMIT;
