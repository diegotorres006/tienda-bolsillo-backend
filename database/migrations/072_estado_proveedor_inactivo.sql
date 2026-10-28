-- =============================================================================
-- MIGRACION 072 - ESTADO INACTIVO PARA PROVEEDORES
-- =============================================================================
-- Al eliminar una cuenta, AccountDeletionService anonimiza el perfil y deja
-- usuarios.estado = INACTIVO, pero proveedores.estado se quedaba en ACTIVO
-- porque estado_proveedor_enum solo tenia ACTIVO/PENDIENTE. Resultado: un
-- proveedor ya anonimizado (sin nombre, sin RUC real) seguia contando como
-- activo para cualquier filtro que mire proveedores.estado.
--
-- estado_cliente_enum ya tenia INACTIVO desde la migracion 043; esto nivela
-- proveedores con esa misma semantica.
--
-- ALTER TYPE ... ADD VALUE no puede usarse en la misma transaccion que lo
-- crea, pero esta migracion solo agrega el valor (no lo consume), asi que
-- corre sin problema dentro del BEGIN/COMMIT.
-- =============================================================================

BEGIN;

ALTER TYPE estado_proveedor_enum ADD VALUE IF NOT EXISTS 'INACTIVO';

COMMIT;
