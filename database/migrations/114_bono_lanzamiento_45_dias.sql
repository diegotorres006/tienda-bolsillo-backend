-- Nuevas pruebas: 45 días, como el Home. No recorta beneficios concedidos.
-- Aplicar después de las migraciones anteriores, antes de desplegar el servicio.
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM planes WHERE tipo = 'FREEMIUM') THEN
        RAISE EXCEPTION 'Falta el plan FREEMIUM: aplicar las migraciones previas';
    END IF;
END
$$;

UPDATE planes
SET dias_prueba_gratis = 45,
    descripcion = 'Plan gratuito de adopción inicial, 45 días de prueba',
    updated_at = now()
WHERE tipo = 'FREEMIUM';

-- No se eligen ni borran duplicados: si existen, el índice aborta la
-- transacción para que se revisen sin perder historial.
CREATE UNIQUE INDEX IF NOT EXISTS ux_suscripciones_proveedor_bono
    ON suscripciones (proveedor_id);

-- Identidad histórica del local, deliberadamente sin ON DELETE CASCADE ni
-- FK al local: borrar el local no borra que ya recibió su activación.
CREATE TABLE IF NOT EXISTS bonos_lanzamiento_local (
    local_id INTEGER PRIMARY KEY,
    proveedor_id INTEGER NOT NULL,
    fecha_inicio TIMESTAMP NOT NULL,
    fecha_vencimiento TIMESTAMP,
    registrado_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (fecha_vencimiento IS NULL OR fecha_vencimiento >= fecha_inicio)
);

-- Reservar los locales existentes, incluso si ya cambiaron a Premium.
-- No conceder un bono nuevo por migrar, renovar o volver a ejecutar el SQL.
INSERT INTO bonos_lanzamiento_local
    (local_id, proveedor_id, fecha_inicio, fecha_vencimiento)
SELECT l.id, l.proveedor_id, s.fecha_inicio, s.fecha_vencimiento
FROM locales_proveedor l
JOIN suscripciones s ON s.proveedor_id = l.proveedor_id
ON CONFLICT (local_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS avisos_suscripcion (
    suscripcion_id INTEGER NOT NULL REFERENCES suscripciones(id) ON DELETE CASCADE,
    fecha_vencimiento TIMESTAMP NOT NULL,
    umbral INTEGER NOT NULL CHECK (umbral IN (10, 5, 3, 2, 1, 0)),
    PRIMARY KEY (suscripcion_id, fecha_vencimiento, umbral)
);

COMMIT;
