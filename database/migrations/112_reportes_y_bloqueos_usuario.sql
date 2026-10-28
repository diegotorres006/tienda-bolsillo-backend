-- ============================================================
-- MIGRACIÓN 112 - Reportar y bloquear usuario (moderación de chat)
-- ============================================================
-- El chat entre cliente y proveedor es texto libre + fotos sin ningún
-- mecanismo de reportar/bloquear -- requisito de App Store Guideline 1.2
-- (Safety / User Generated Content) para apps con mensajería entre
-- usuarios. Dos tablas nuevas, independientes del estado ACTIVA/BLOQUEADA
-- de `conversaciones` (que es un bloqueo de ciclo de vida del pedido, no
-- una decisión del usuario):
--
-- `bloqueos_usuario`: quién bloqueó a quién. Bidireccional en el chequeo
-- de envío (ninguna de las dos partes le puede escribir a la otra), pero
-- la fila registra la dirección real (quién bloqueó a quién) para poder
-- desbloquear solo del lado de quien bloqueó.
--
-- `reportes_usuario`: reporte de abuso, uno por incidente (no UNIQUE),
-- para que la mesa de ayuda (permiso `mesa_ayuda`, ya usado por
-- soporte.py) los revise.
--
-- Es re-ejecutable: CREATE TABLE IF NOT EXISTS.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS bloqueos_usuario (
    id BIGSERIAL PRIMARY KEY,
    usuario_id INTEGER NOT NULL REFERENCES usuarios (id) ON DELETE CASCADE,
    bloqueado_usuario_id INTEGER NOT NULL REFERENCES usuarios (id) ON DELETE CASCADE,
    conversacion_id BIGINT REFERENCES conversaciones (id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_bloqueo_usuario UNIQUE (usuario_id, bloqueado_usuario_id),
    CONSTRAINT chk_bloqueo_no_autobloqueo CHECK (usuario_id <> bloqueado_usuario_id)
);

CREATE INDEX IF NOT EXISTS idx_bloqueos_usuario_bloqueado
    ON bloqueos_usuario (bloqueado_usuario_id);

COMMENT ON TABLE bloqueos_usuario IS
    'Bloqueo de mensajería iniciado por un usuario contra otro (moderación de chat), no relacionado con el estado ACTIVA/BLOQUEADA de conversaciones (ciclo de vida del pedido).';

CREATE TABLE IF NOT EXISTS reportes_usuario (
    id BIGSERIAL PRIMARY KEY,
    reportante_usuario_id INTEGER NOT NULL REFERENCES usuarios (id) ON DELETE CASCADE,
    reportado_usuario_id INTEGER NOT NULL REFERENCES usuarios (id) ON DELETE CASCADE,
    conversacion_id BIGINT REFERENCES conversaciones (id) ON DELETE SET NULL,
    motivo VARCHAR(30) NOT NULL,
    descripcion TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_reporte_motivo CHECK (
        motivo IN (
            'ACOSO_O_LENGUAJE_ABUSIVO',
            'ESTAFA_O_FRAUDE',
            'CONTENIDO_INAPROPIADO',
            'SPAM',
            'OTRO'
        )
    ),
    CONSTRAINT chk_reporte_no_autoreporte CHECK (reportante_usuario_id <> reportado_usuario_id)
);

CREATE INDEX IF NOT EXISTS idx_reportes_usuario_reportado
    ON reportes_usuario (reportado_usuario_id);

COMMENT ON TABLE reportes_usuario IS
    'Reportes de abuso entre usuarios (uno por incidente), para revisión de la mesa de ayuda.';

COMMIT;
