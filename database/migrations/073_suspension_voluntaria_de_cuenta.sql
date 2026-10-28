-- =============================================================================
-- MIGRACION 073 - SUSPENSION VOLUNTARIA DE CUENTA
-- =============================================================================
-- Hasta ahora la unica salida que tenia un usuario era DELETE /profile/account,
-- que es irreversible por diseno (reescribe el email y reemplaza el password
-- por un hash aleatorio). Esta migracion habilita una pausa reversible.
--
-- Por que un valor nuevo y no reusar INACTIVO: INACTIVO ya significa dos cosas
-- distintas y no distinguibles en BD -- cuenta eliminada+anonimizada
-- (account_deletion_service) y staff interno deshabilitado por un admin
-- (admin_usuario_service). Un tercer significado encima haria imposible saber
-- si una cuenta se puede retomar.
--
-- El sufijo _VOLUNTARIO deja espacio a un SUSPENDIDO_ADMIN futuro (suspension
-- punitiva, donde el usuario NO puede auto-reactivarse) sin volver a tocar el
-- tipo.
--
-- Se salta el numero 072: lo ocupa la rama feat/suspender-cuenta, todavia sin
-- mergear. Un hueco es inofensivo; una colision de numero no.
-- =============================================================================

BEGIN;

ALTER TYPE estado_usuario_enum ADD VALUE IF NOT EXISTS 'SUSPENDIDO_VOLUNTARIO';

-- Auditoria: desde cuando esta pausada la cuenta. Permite mas adelante aplicar
-- politica de retencion sobre cuentas suspendidas hace mucho.
ALTER TABLE public.usuarios
    ADD COLUMN IF NOT EXISTS fecha_suspension TIMESTAMP NULL;

COMMENT ON COLUMN public.usuarios.fecha_suspension IS
    'Momento de la ultima suspension voluntaria. Se limpia al reactivar.';

COMMIT;
