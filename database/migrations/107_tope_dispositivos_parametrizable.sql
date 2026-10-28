-- ============================================================
-- MIGRACIÓN 107 - Tope de dispositivos parametrizable por cuenta
-- ============================================================
-- El tope de 3 dispositivos concurrentes (migración 105/106) era una
-- constante global en el código. Pasa a ser una columna por cuenta:
-- el modelo de negocio es cobrarle a un cliente o proveedor para subirle
-- el número de dispositivos que puede tener abiertos con la misma sesión
-- a la vez -- necesita poder variar cuenta por cuenta, no cambiar para
-- todos.
--
-- Default 3 para que ninguna cuenta existente pierda dispositivos con
-- este cambio (mismo comportamiento que tenían hasta ahora).
--
-- No hay todavía un endpoint que suba este número -- por ahora se hace
-- con UPDATE directo:
--   UPDATE usuarios SET max_dispositivos_concurrentes = 5 WHERE id = :id;
--
-- Es re-ejecutable: usa IF NOT EXISTS.
-- ============================================================

BEGIN;

ALTER TABLE usuarios
    ADD COLUMN IF NOT EXISTS max_dispositivos_concurrentes INTEGER NOT NULL DEFAULT 3;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conname = 'chk_max_dispositivos_concurrentes_positivo'
    ) THEN
        ALTER TABLE usuarios
            ADD CONSTRAINT chk_max_dispositivos_concurrentes_positivo
            CHECK (max_dispositivos_concurrentes > 0);
    END IF;
END $$;

COMMENT ON COLUMN usuarios.max_dispositivos_concurrentes IS
    'Tope de sesiones (dispositivos) simultáneas para esta cuenta cuando cuenta_concurrente=True. Por cuenta, no global -- habilita cobrar por subirlo.';

COMMIT;
