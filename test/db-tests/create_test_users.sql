-- ============================================================
-- Usuarios de prueba para el entorno local
-- ============================================================
-- Reemplaza a create_final_user.sql y create_proveedor_user.sql, que
-- localserver.sh invocaba pero ya no existen en el repo.
--
-- El proveedor viene con local y coordenadas reales de Cuenca porque desde la
-- migración 079 el emparejamiento filtra por cercanía: un proveedor sin
-- dirección ubicable no recibe avisos ni ve pedidos, y el entorno recién
-- levantado parecería roto sin motivo.
--
-- Credenciales (ambos): Test1234!
--   cliente@example.com     CLIENTE_FINAL, nivel N1_APROBADO
--   proveedor@example.com   PROVEEDOR, local en el centro de Cuenca
--
-- El hash es argon2id generado con el propio hasher del servicio
-- (tdservice.app.utils.password.hash_password).
-- ============================================================

BEGIN;

DELETE FROM direcciones WHERE local_proveedor_id IN (
    SELECT id FROM locales_proveedor WHERE codigo_local LIKE 'TEST-%');
DELETE FROM locales_proveedor WHERE codigo_local LIKE 'TEST-%';
DELETE FROM proveedor_categoria WHERE proveedor_id IN (
    SELECT id FROM proveedores WHERE codigo_proveedor LIKE 'TEST-%');
DELETE FROM proveedores WHERE codigo_proveedor LIKE 'TEST-%';
DELETE FROM clientes WHERE codigo_cliente LIKE 'TEST-%';
DELETE FROM usuarios_roles WHERE usuario_id IN (
    SELECT id FROM usuarios WHERE email IN ('cliente@example.com', 'proveedor@example.com'));
DELETE FROM usuarios WHERE email IN ('cliente@example.com', 'proveedor@example.com');

WITH nuevo_usuario AS (
    INSERT INTO usuarios (email, password_hash, estado, email_verified,
                          acepta_terminos, acepta_uso_datos)
    VALUES ('cliente@example.com',
            '$argon2id$v=19$m=65536,t=3,p=4$k9dzmIWzqcQ+1Z7JmL2kLQ$xp2olT87q01GRQHqPNzsEnEYUm+giMz9rFfrzE671TI',
            'ACTIVO', true, true, true)
    RETURNING id
), rol AS (
    INSERT INTO usuarios_roles (usuario_id, rol)
    SELECT id, 'CLIENTE_FINAL' FROM nuevo_usuario
)
INSERT INTO clientes (usuario_id, tipo_persona, codigo_cliente, primer_nombre,
                      apellido_paterno, nivel_registro, estado)
SELECT id, 'N', 'TEST-CLI-01', 'Cliente', 'Prueba', 'N1_APROBADO', 'ACTIVO'
FROM nuevo_usuario;

WITH nuevo_usuario AS (
    INSERT INTO usuarios (email, password_hash, estado, email_verified,
                          acepta_terminos, acepta_uso_datos)
    VALUES ('proveedor@example.com',
            '$argon2id$v=19$m=65536,t=3,p=4$k9dzmIWzqcQ+1Z7JmL2kLQ$xp2olT87q01GRQHqPNzsEnEYUm+giMz9rFfrzE671TI',
            'ACTIVO', true, true, true)
    RETURNING id
), rol AS (
    INSERT INTO usuarios_roles (usuario_id, rol)
    SELECT id, 'PROVEEDOR' FROM nuevo_usuario
), nuevo_proveedor AS (
    INSERT INTO proveedores (usuario_id, tipo_persona, ruc, codigo_proveedor,
                             nombre_comercial, estado)
    SELECT id, 'J', '0190000000001', 'TEST-PRV-01', 'Negocio de Prueba', 'ACTIVO'
    FROM nuevo_usuario
    RETURNING id
), categorias_del_proveedor AS (
    INSERT INTO proveedor_categoria (proveedor_id, categoria_id)
    SELECT np.id, c.id FROM nuevo_proveedor np CROSS JOIN categorias c
    WHERE c.id <= 5
), nuevo_local AS (
    INSERT INTO locales_proveedor (proveedor_id, tipo_local, codigo_local,
                                   nombre_local, estado)
    SELECT id, 'MATRIZ', 'TEST-LOC-01', 'Local de Prueba', 'ACTIVO'
    FROM nuevo_proveedor
    RETURNING id
)
INSERT INTO direcciones (local_proveedor_id, tipo_direccion, referencia,
                         latitud, longitud, es_principal, estado)
SELECT id, 'LOCAL_PRINCIPAL', 'Centro de Cuenca',
       -2.90055500, -79.00453100, true, 'ACTIVO'
FROM nuevo_local;

COMMIT;
