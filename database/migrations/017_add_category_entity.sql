-- =============================================================================
-- MIGRACIÓN 017 - MODELO FLEXIBLE DE CATEGORÍAS
-- =============================================================================
-- Permite:
-- - proveedores con productos
-- - proveedores con servicios
-- - proveedores con ambos
-- - múltiples especializaciones
-- =============================================================================



-- -----------------------------------------------------------------------------
-- 1. TABLA SECTORES: PRODUCTOS o SERVICIOS
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS sectores (

    id SERIAL PRIMARY KEY,

    nombre VARCHAR(50) NOT NULL,

    estado VARCHAR(20) NOT NULL DEFAULT 'ACTIVO',

    created_at TIMESTAMP NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMP NOT NULL DEFAULT NOW()

);

CREATE UNIQUE INDEX IF NOT EXISTS uq_sectores_nombre
ON sectores(nombre);



-- -----------------------------------------------------------------------------
-- 2. TABLA CATEGORIAS: PROVEEDORES DE PRODUCTOS, PROVEEDORES DE SERVICIOS O AMBOS
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS categorias (

    id SERIAL PRIMARY KEY,

    sector_id INTEGER NOT NULL
        REFERENCES sectores(id)
        ON DELETE RESTRICT,

    nombre VARCHAR(120) NOT NULL,

    descripcion TEXT,

    estado VARCHAR(20) NOT NULL DEFAULT 'ACTIVO',

    created_at TIMESTAMP NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMP NOT NULL DEFAULT NOW()

);

CREATE INDEX IF NOT EXISTS idx_categorias_sector
ON categorias(sector_id);

CREATE UNIQUE INDEX IF NOT EXISTS uq_categorias_sector_nombre
ON categorias(sector_id, nombre);



-- -----------------------------------------------------------------------------
-- 3. RELACION PROVEEDOR - CATEGORIA (N:M)
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS proveedor_categoria (

    proveedor_id INTEGER NOT NULL
        REFERENCES proveedores(id)
        ON DELETE CASCADE,

    categoria_id INTEGER NOT NULL
        REFERENCES categorias(id)
        ON DELETE CASCADE,

    created_at TIMESTAMP NOT NULL DEFAULT NOW(),

    PRIMARY KEY (proveedor_id, categoria_id)

);

CREATE INDEX IF NOT EXISTS idx_pc_proveedor
ON proveedor_categoria(proveedor_id);

CREATE INDEX IF NOT EXISTS idx_pc_categoria
ON proveedor_categoria(categoria_id);



-- -----------------------------------------------------------------------------
-- 4. TABLA SOLICITUDES
-- -----------------------------------------------------------------------------

ALTER TABLE solicitudes
ADD COLUMN IF NOT EXISTS categoria_id INTEGER;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'fk_solicitudes_categoria'
    ) THEN
        ALTER TABLE solicitudes
        ADD CONSTRAINT fk_solicitudes_categoria
        FOREIGN KEY (categoria_id)
        REFERENCES categorias(id)
        ON DELETE SET NULL;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_solicitudes_categoria
ON solicitudes(categoria_id);

-- campo para "Otro" cuando el usuario elige un producto o servico que no esta en la db 
ALTER TABLE solicitudes
ADD COLUMN IF NOT EXISTS categoria_otro VARCHAR(100);


-- -----------------------------------------------------------------------------
-- 5. RELACION SOLICITUD - CATEGORIA (N:M)
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS solicitud_categoria (

    solicitud_id INTEGER NOT NULL
        REFERENCES solicitudes(id)
        ON DELETE CASCADE,

    categoria_id INTEGER NOT NULL
        REFERENCES categorias(id)
        ON DELETE CASCADE,

    created_at TIMESTAMP NOT NULL DEFAULT NOW(),

    PRIMARY KEY (solicitud_id, categoria_id)

);

CREATE INDEX IF NOT EXISTS idx_sc_solicitud
ON solicitud_categoria(solicitud_id);

CREATE INDEX IF NOT EXISTS idx_sc_categoria
ON solicitud_categoria(categoria_id);

INSERT INTO solicitud_categoria (solicitud_id, categoria_id)
SELECT s.id, s.categoria_id
FROM solicitudes s
WHERE s.categoria_id IS NOT NULL
ON CONFLICT DO NOTHING;