-- ============================================================
-- Migration 012: Modelo bancario normalizado
--   bancos        → catálogo de bancos
--   cuentas       → cuentas bancarias de usuarios
--   transferencias → registro de transferencias ligadas a transacciones
-- ============================================================

-- Enum de tipo de cuenta
CREATE TYPE "tipo_cuenta_enum" AS ENUM (
    'CORRIENTE',
    'AHORROS'
);

-- ── Catálogo de bancos ────────────────────────────────────────────────
CREATE TABLE public.bancos (
    id          SERIAL PRIMARY KEY,
    nombre_banco VARCHAR(150) NOT NULL,
    codigo_banco VARCHAR(20)  NULL,          -- opcional (SWIFT, código interno)
    estado       public."estado_enum" DEFAULT 'ACTIVO',
    created_at   TIMESTAMP DEFAULT now(),
    updated_at   TIMESTAMP DEFAULT now()
);

COMMENT ON TABLE public.bancos
    IS 'Catálogo de bancos disponibles en el sistema';

-- ── Cuentas bancarias de usuarios ────────────────────────────────────
CREATE TABLE public.cuentas (
    id             SERIAL PRIMARY KEY,
    banco_id       INTEGER NOT NULL,
    usuario_id     INTEGER NOT NULL,
    numero_cuenta  VARCHAR(30) NOT NULL,
    tipo_cuenta    public."tipo_cuenta_enum" NOT NULL,
    nombre_titular VARCHAR(150) NOT NULL,
    ci_ruc         VARCHAR(13) NOT NULL,
    email          VARCHAR(100) NULL,
    estado         public."estado_enum" DEFAULT 'ACTIVO',
    created_at     TIMESTAMP DEFAULT now(),
    updated_at     TIMESTAMP DEFAULT now(),

    CONSTRAINT cuentas_banco_id_fkey
        FOREIGN KEY (banco_id) REFERENCES public.bancos(id),

    CONSTRAINT cuentas_usuario_id_fkey
        FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id),

    CONSTRAINT cuentas_numero_cuenta_key UNIQUE (numero_cuenta)
);

COMMENT ON TABLE public.cuentas
    IS 'Cuentas bancarias registradas por los usuarios (clientes y proveedores)';

-- ── Transferencias bancarias ──────────────────────────────────────────
CREATE TABLE public.transferencias (
    id                   SERIAL PRIMARY KEY,
    cuenta_origen_id     INTEGER NOT NULL,
    cuenta_destino_id    INTEGER NOT NULL,
    transaccion_id       INTEGER NULL,
    referencia           VARCHAR(255) NULL,
    fecha_transferencia  TIMESTAMP DEFAULT now(),

    CONSTRAINT transferencias_cuenta_origen_fkey
        FOREIGN KEY (cuenta_origen_id) REFERENCES public.cuentas(id),

    CONSTRAINT transferencias_cuenta_destino_fkey
        FOREIGN KEY (cuenta_destino_id) REFERENCES public.cuentas(id),

    CONSTRAINT transferencias_transaccion_id_fkey
        FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id)
);

COMMENT ON TABLE public.transferencias
    IS 'Registro de transferencias bancarias asociadas a transacciones de la plataforma';
