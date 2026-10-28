-- ============================================================
-- MIGRACIÓN 081 - Descubrimiento progresivo, en minutos y con tope en km
-- ============================================================
-- La 062 amplió el radio cada 12 horas, dos veces como máximo. Con pedidos
-- que expiran en 3 días eso significaba que un pedido sin ofertas pasaba su
-- primer día entero encerrado en el radio inicial. El descubrimiento llegaba
-- tarde para servir de algo.
--
-- El esquema nuevo arranca apretado y se abre rápido: 5 km, +2 km cada 5
-- minutos, hasta 15 km. Un pedido recorre toda la ciudad en 25 minutos.
-- El radio inicial deja de ser "dónde se busca" y pasa a ser "a quién se le
-- da la primera oportunidad" -- que es el negocio de la cuadra.
--
-- Dos cambios de forma, no solo de valores:
--
-- 1. El tope pasa de contar veces a contar kilómetros. "Máximo 2
--    ampliaciones" obligaba a rehacer la cuenta cada vez que se tocaba el
--    incremento; "hasta 15 km" dice directamente hasta dónde llega y
--    sobrevive a cualquier cambio del escalón.
--
-- 2. La espera pasa de horas a minutos. En horas, 5 minutos se escribiría
--    0.083, que nadie quiere editar desde un panel de administración.
--
-- Los pedidos que hoy estén por encima de 15 km (la 062 permitía llegar a
-- 18) se dejan como están: bajarles el radio en caliente les quitaría
-- proveedores que ya los vieron. Simplemente dejan de crecer.
-- ============================================================

BEGIN;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'radio_busqueda_km',
        '5'::jsonb,
        'Radio inicial en kilometros, alrededor de la ubicacion del pedido, dentro del cual los negocios reciben el aviso'
    ),
    (
        'descubrimiento_ampliacion_radio_km',
        '2'::jsonb,
        'Kilometros que se suman al radio en cada ampliacion de un pedido que sigue sin ofertas'
    ),
    (
        'descubrimiento_minutos_sin_ofertas',
        '5'::jsonb,
        'Minutos que un pedido debe llevar sin una sola oferta antes de que el sistema amplie su radio'
    ),
    (
        'descubrimiento_radio_maximo_km',
        '15'::jsonb,
        'Radio maximo en kilometros al que puede llegar un pedido ampliandose'
    )
ON CONFLICT (clave) DO UPDATE
    SET valor = EXCLUDED.valor,
        descripcion = EXCLUDED.descripcion,
        updated_at = now();

-- Reemplazados: la espera ahora se mide en minutos y el tope en kilometros.
DELETE FROM parametros_sistema
 WHERE clave IN ('descubrimiento_horas_sin_ofertas', 'descubrimiento_ampliaciones_max');

COMMIT;
