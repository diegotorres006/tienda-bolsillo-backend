-- ============================================================
-- MIGRACIÓN 104 - Ajuste de tiempos del descubrimiento progresivo
-- ============================================================
-- Con 5 minutos por escalón y +2 km por escalón, un negocio a 9-11 km del
-- pedido esperaba 10-15 minutos para enterarse (ver 081). Se ajustan los
-- dos parámetros que determinan esa espera:
--
--   - descubrimiento_minutos_sin_ofertas: 5 -> 2 minutos entre escalones.
--   - descubrimiento_ampliacion_radio_km: 2 -> 5 km por escalón.
--
-- El radio inicial (radio_busqueda_km, 5 km) y el tope
-- (descubrimiento_radio_maximo_km, 15 km) no cambian: la prioridad del
-- negocio de la cuadra y el límite absoluto de la búsqueda siguen igual.
-- ============================================================

BEGIN;

UPDATE parametros_sistema
   SET valor = '2'::jsonb,
       updated_at = now()
 WHERE clave = 'descubrimiento_minutos_sin_ofertas';

UPDATE parametros_sistema
   SET valor = '5'::jsonb,
       updated_at = now()
 WHERE clave = 'descubrimiento_ampliacion_radio_km';

COMMIT;
