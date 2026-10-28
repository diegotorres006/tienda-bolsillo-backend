-- =============================================================================
-- Migración 010: Sistema de llamadas 1 a 1 + multi-device FCM
-- =============================================================================
-- Ejecutar en orden. Requiere PostgreSQL >= 13 (gen_random_uuid() disponible).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. DISPOSITIVOS DE USUARIO
--    Reemplaza fcm_token único en usuarios por tabla multi-dispositivo.
--    Máximo 5 dispositivos por usuario (enforced en aplicación).
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS dispositivos_usuario (
    id          SERIAL       PRIMARY KEY,
    usuario_id  INTEGER      NOT NULL
                             REFERENCES usuarios(id) ON DELETE CASCADE,
    fcm_token   TEXT         NOT NULL,
    plataforma  VARCHAR(20)  NOT NULL
                             CHECK (plataforma IN ('android', 'ios', 'web')),
    created_at  TIMESTAMP    NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMP    NOT NULL DEFAULT NOW()
);

-- Índice único en el token (un mismo token no puede pertenecer a dos usuarios)
CREATE UNIQUE INDEX IF NOT EXISTS uq_dispositivos_fcm_token
    ON dispositivos_usuario (fcm_token);

-- Índice para consultas por usuario
CREATE INDEX IF NOT EXISTS idx_dispositivos_usuario_id
    ON dispositivos_usuario (usuario_id);

-- Migrar tokens existentes en la tabla usuarios (si los hay)
INSERT INTO dispositivos_usuario (usuario_id, fcm_token, plataforma, created_at, updated_at)
SELECT
    id,
    fcm_token,
    COALESCE(LOWER(current_platform), 'android'),
    COALESCE(updated_at, NOW()),
    NOW()
FROM usuarios
WHERE fcm_token IS NOT NULL
ON CONFLICT (fcm_token) DO NOTHING;

-- Nota: NO eliminamos fcm_token/current_platform de usuarios por compatibilidad
-- con código legacy. Se deprecan pero no se borran en esta migración.


-- -----------------------------------------------------------------------------
-- 2. TIPO ENUM PARA ESTADO DE LLAMADA
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_type WHERE typname = 'estado_llamada'
    ) THEN
        CREATE TYPE estado_llamada AS ENUM (
            'calling',      -- cliente inició, enviando FCM
            'ringing',      -- FCM enviado, proveedor timbrando
            'connecting',   -- proveedor aceptó, tokens generados
            'active',       -- ambos en canal Agora
            'rejected',     -- proveedor rechazó
            'timeout',      -- sin respuesta en 45 s
            'ended'         -- finalizada normalmente
        );
    END IF;
END;
$$;


-- -----------------------------------------------------------------------------
-- 3. TABLA DE LLAMADAS
--    Máquina de estados: calling → ringing → connecting → active → ended
--                                          ↓              ↘ rejected
--                                        timeout
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS llamadas (
    id                      SERIAL          PRIMARY KEY,

    -- Identificador público de la llamada (UUID)
    call_id                 UUID            NOT NULL DEFAULT gen_random_uuid(),

    -- Partes de la llamada
    cliente_id              INTEGER         NOT NULL REFERENCES clientes(id),
    proveedor_id            INTEGER         NOT NULL REFERENCES proveedores(id),

    -- Estado actual (máquina de estados)
    estado                  estado_llamada  NOT NULL DEFAULT 'calling',

    -- Canal de Agora (se asigna al aceptar; nulo hasta entonces)
    canal_agora             VARCHAR(255),

    -- Dispositivo del proveedor que respondió (nulo hasta aceptación)
    dispositivo_respondio_id INTEGER        REFERENCES dispositivos_usuario(id)
                                            ON DELETE SET NULL,

    -- Timestamps de ciclo de vida
    iniciada_at             TIMESTAMP       NOT NULL DEFAULT NOW(),
    timbrado_at             TIMESTAMP,      -- cuando se envió FCM al proveedor
    aceptada_at             TIMESTAMP,      -- cuando proveedor aceptó
    finalizada_at           TIMESTAMP,      -- cuando terminó (cualquier motivo)
    razon_fin               VARCHAR(50),    -- ended | rejected | timeout | error

    created_at              TIMESTAMP       NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMP       NOT NULL DEFAULT NOW()
);

-- Índice único en call_id para lookups rápidos
CREATE UNIQUE INDEX IF NOT EXISTS uq_llamadas_call_id
    ON llamadas (call_id);

CREATE INDEX IF NOT EXISTS idx_llamadas_cliente_id
    ON llamadas (cliente_id);

CREATE INDEX IF NOT EXISTS idx_llamadas_proveedor_id
    ON llamadas (proveedor_id);

-- Índice parcial: consultas de llamadas activas son frecuentes
CREATE INDEX IF NOT EXISTS idx_llamadas_activas
    ON llamadas (cliente_id, proveedor_id)
    WHERE estado IN ('calling', 'ringing', 'connecting', 'active');
