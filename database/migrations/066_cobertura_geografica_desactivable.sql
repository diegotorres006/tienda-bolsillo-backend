-- ============================================================
-- MIGRACIÓN 066 - Cobertura geográfica: restricción parametrizable (on/off)
-- ============================================================
-- Hasta ahora "cobertura_cuenca" (migración 050) era todo o nada: el radio
-- siempre se comparaba contra la distancia real. No había forma de
-- desactivar la restricción geográfica sin borrar la fila -- lo que
-- activaba el fallback hardcodeado del backend (25km de Cuenca), no un
-- "sin restricción" real.
--
-- Se agrega la clave "activo" al JSON para poder prender/apagar la
-- restricción desde el admin sin deploy (ver
-- utils/location_validation.py). Por ahora se deja en `false`: el
-- servicio acepta cualquier ubicación en el mundo para registro de
-- proveedores y creación de solicitudes, sin importar la distancia a
-- Cuenca. El lat/lon/radius_km existentes se conservan tal cual quedaron
-- en el admin, para poder reactivar la restricción más adelante sin
-- perder el valor configurado.
-- ============================================================

BEGIN;

UPDATE parametros_sistema
SET valor = valor || '{"activo": false}'::jsonb,
    updated_at = now()
WHERE clave = 'cobertura_cuenca';

COMMIT;
