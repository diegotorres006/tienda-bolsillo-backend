-- ============================================================
-- 014_chat.sql — Sistema de Chat (Conversaciones + Mensajes)
-- ============================================================
-- Reglas de negocio:
--   · Conversación requiere oferta válida (cliente + proveedor + oferta).
--   · Solo el cliente puede iniciar (iniciada_por_cliente se activa al primer
--     mensaje del cliente).
--   · Estado ACTIVA: escritura permitida para ambos.
--   · Estado BLOQUEADA: se bloquea cuando la solicitud fue aceptada con OTRA
--     oferta o cuando la solicitud fue cerrada sin aceptar ninguna.
--   · La conversación cuya oferta fue aceptada NO se bloquea.
--   · Soporte futuro para imágenes: columna imagen_base64 en mensajes.
-- ============================================================

-- 1. Tabla de conversaciones
CREATE TABLE IF NOT EXISTS conversaciones (
    id               BIGSERIAL PRIMARY KEY,
    oferta_id        INTEGER NOT NULL
                         REFERENCES ofertas(id) ON DELETE CASCADE,
    cliente_id       INTEGER NOT NULL
                         REFERENCES clientes(id) ON DELETE CASCADE,
    proveedor_id     INTEGER NOT NULL
                         REFERENCES proveedores(id) ON DELETE CASCADE,
    -- ACTIVA | BLOQUEADA
    estado           VARCHAR(20) NOT NULL DEFAULT 'ACTIVA'
                         CHECK (estado IN ('ACTIVA', 'BLOQUEADA')),
    -- True una vez que el cliente envía el primer mensaje
    iniciada_por_cliente BOOLEAN NOT NULL DEFAULT FALSE,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Una sola conversación por (cliente, proveedor, oferta)
    CONSTRAINT uq_conversacion_oferta UNIQUE (oferta_id, cliente_id, proveedor_id)
);

-- 2. Tabla de mensajes
CREATE TABLE IF NOT EXISTS mensajes (
    id               BIGSERIAL PRIMARY KEY,
    conversacion_id  BIGINT NOT NULL
                         REFERENCES conversaciones(id) ON DELETE CASCADE,
    -- Quién envió: CLIENTE o PROVEEDOR
    remitente_tipo   VARCHAR(10) NOT NULL
                         CHECK (remitente_tipo IN ('CLIENTE', 'PROVEEDOR')),
    -- ID del cliente o proveedor según remitente_tipo
    remitente_id     INTEGER NOT NULL,
    -- Contenido de texto (NULL solo si tipo_contenido = IMAGE)
    contenido        TEXT,
    -- TEXT ahora; IMAGE preparado para el futuro
    tipo_contenido   VARCHAR(10) NOT NULL DEFAULT 'TEXT'
                         CHECK (tipo_contenido IN ('TEXT', 'IMAGE')),
    -- Base64 del imagen (reservado para expansión futura)
    imagen_base64    TEXT,
    enviado_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Marcado cuando el destinatario lee el mensaje
    leido_at         TIMESTAMPTZ,
    -- Al menos uno de contenido o imagen_base64 debe existir
    CONSTRAINT chk_mensaje_tiene_contenido
        CHECK (contenido IS NOT NULL OR imagen_base64 IS NOT NULL)
);

-- 3. Índices
CREATE INDEX IF NOT EXISTS idx_conversaciones_cliente
    ON conversaciones(cliente_id);

CREATE INDEX IF NOT EXISTS idx_conversaciones_proveedor
    ON conversaciones(proveedor_id);

CREATE INDEX IF NOT EXISTS idx_conversaciones_oferta
    ON conversaciones(oferta_id);

CREATE INDEX IF NOT EXISTS idx_conversaciones_estado
    ON conversaciones(estado);

-- Índice compuesto para paginación de mensajes por conversación
CREATE INDEX IF NOT EXISTS idx_mensajes_conversacion_enviado
    ON mensajes(conversacion_id, enviado_at DESC);

CREATE INDEX IF NOT EXISTS idx_mensajes_remitente
    ON mensajes(remitente_id, remitente_tipo);

-- Índice para contar mensajes no leídos rápidamente
CREATE INDEX IF NOT EXISTS idx_mensajes_leido_at
    ON mensajes(conversacion_id, leido_at)
    WHERE leido_at IS NULL;


-- Enlaza llamadas con conversaciones de chat.
-- Permite registrar la llamada como un mensaje especial (tipo CALL)
-- dentro de la conversación del chat, y actualizarlo con el resultado.

ALTER TABLE llamadas
  ADD COLUMN conversacion_id INTEGER REFERENCES conversaciones(id) ON DELETE SET NULL,
  ADD COLUMN chat_mensaje_id INTEGER REFERENCES mensajes(id) ON DELETE SET NULL;


-- Eliminar el constraint inline auto-generado por PostgreSQL en CREATE TABLE
ALTER TABLE mensajes
    DROP CONSTRAINT IF EXISTS mensajes_tipo_contenido_check;

-- Eliminar constraint nombrado (si existe de una ejecución previa)
ALTER TABLE mensajes
    DROP CONSTRAINT IF EXISTS chk_mensaje_tipo_contenido;

-- Nuevo constraint con todos los tipos válidos
ALTER TABLE mensajes
    ADD CONSTRAINT chk_mensaje_tipo_contenido
    CHECK (tipo_contenido IN ('TEXT', 'IMAGE', 'CALL', 'EVENT'));
