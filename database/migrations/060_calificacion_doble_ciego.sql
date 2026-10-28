-- =============================================================================
-- MIGRACION 060 - CALIFICACION A DOBLE CIEGO
-- =============================================================================
-- Hoy una calificacion es visible apenas se crea, asi que quien califica
-- segundo ya vio como lo calificaron a el. Eso convierte la calificacion en
-- una herramienta de represalia y hace que la reputacion mida el miedo a la
-- respuesta, no el servicio.
--
-- Ahora quedan ocultas hasta que ambas partes hayan calificado, o hasta que
-- venza el plazo -- lo que ocurra primero. Al revelarse, se revelan las dos a
-- la vez.
--
-- El promedio tambien tiene que excluir las no reveladas: si el promedio se
-- mueve, el otro lado deduce la nota sin necesidad de verla.
--
-- Las calificaciones existentes se dan por reveladas: ya eran publicas y
-- ocultarlas ahora borraria reputacion ya ganada.
-- =============================================================================

BEGIN;

ALTER TABLE calificaciones
    ADD COLUMN IF NOT EXISTS revelada BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS fecha_revelacion TIMESTAMP NULL;

UPDATE calificaciones
SET revelada = TRUE,
    fecha_revelacion = COALESCE(fecha_revelacion, created_at)
WHERE revelada IS FALSE;

-- El job busca las pendientes por antiguedad.
CREATE INDEX IF NOT EXISTS idx_calificaciones_pendientes_revelar
    ON calificaciones (created_at)
    WHERE revelada IS FALSE;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'calificacion_ventana_revelacion_dias',
        '7'::jsonb,
        'Dias que espera una calificacion a que la contraparte califique antes de revelarse igual'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
