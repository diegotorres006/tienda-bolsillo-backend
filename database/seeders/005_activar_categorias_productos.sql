-- ============================================================
-- Activar todas las categorías del sector PRODUCTOS
-- ============================================================
-- El endpoint GET /categorias (categoria_repository.py::
-- get_all_active_categories) solo devuelve categorías con
-- estado = 'ACTIVO' -- si alguna quedó INACTIVO (desactivada a mano,
-- prueba anterior, etc.) no aparece para crear solicitudes ni ofertas.
-- Este script la reactiva.
--
-- Es re-ejecutable: un UPDATE sobre filas que ya están en ACTIVO no
-- cambia nada.
-- ============================================================

BEGIN;

-- El sector en sí también debe estar activo (por consistencia de datos,
-- aunque hoy el repositorio no lo filtra explícitamente).
UPDATE sectores
   SET estado = 'ACTIVO'
 WHERE nombre = 'PRODUCTOS';

UPDATE categorias c
   SET estado = 'ACTIVO'
  FROM sectores s
 WHERE c.sector_id = s.id
   AND s.nombre = 'PRODUCTOS'
   AND c.estado <> 'ACTIVO';

COMMIT;
