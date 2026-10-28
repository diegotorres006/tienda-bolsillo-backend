-- ============================================================
-- MIGRACIÓN 093 - Traspaso de solicitudes entre locales de la misma red
-- ============================================================
-- Fase 4 (HU-2c) del plan de matriz/sucursales: un traslado nunca es
-- "avisar y ya" -- es una propuesta con ventana de tiempo (10 minutos) que
-- el destino debe confirmar (ack) para que la solicitud pase a su bandeja
-- normal. Si nadie confirma, el job de escalamiento la mueve sola al
-- siguiente eslabón de cadena_escalamiento (migración 092), hasta un
-- destino final garantizado (SIN_ATENDER).
--
-- Es re-ejecutable: la tabla usa CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

-- El modelo SQLAlchemy declara `estado` con Enum(..., create_type=False):
-- asume que el tipo ya existe en Postgres, así que hay que crearlo acá
-- explícitamente (mismo patrón que estado_oferta_enum/estado_solicitud_enum
-- en la migración 043).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'estado_traspaso_enum') THEN
        CREATE TYPE estado_traspaso_enum AS ENUM (
            'PROPUESTO', 'ACEPTADO', 'DECLINADO', 'EXPIRADO', 'SIN_ATENDER', 'CANCELADO'
        );
    END IF;
END
$$;

CREATE TABLE IF NOT EXISTS traspasos_solicitud (
    id SERIAL PRIMARY KEY,
    solicitud_id INTEGER NOT NULL REFERENCES solicitudes (id) ON DELETE CASCADE,
    proveedor_id INTEGER NOT NULL REFERENCES proveedores (id) ON DELETE CASCADE,
    origen_local_id INTEGER NOT NULL REFERENCES locales_proveedor (id),
    destino_local_id INTEGER NOT NULL REFERENCES locales_proveedor (id),
    estado estado_traspaso_enum NOT NULL DEFAULT 'PROPUESTO',
    es_automatico BOOLEAN NOT NULL DEFAULT false,
    creado_por_usuario_id INTEGER REFERENCES usuarios (id),
    expira_en TIMESTAMP NOT NULL,
    resuelto_en TIMESTAMP,
    created_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_traspasos_solicitud_pendientes
    ON traspasos_solicitud (estado, expira_en)
    WHERE estado = 'PROPUESTO';

CREATE INDEX IF NOT EXISTS idx_traspasos_destino
    ON traspasos_solicitud (destino_local_id, estado);

COMMENT ON TABLE traspasos_solicitud IS
    'Propuesta de traslado de una Solicitud a otro local de la misma red, con ventana de confirmación y escalamiento automático.';

COMMIT;
