-- ============================================================
-- MIGRACIÓN 079 - El radio de búsqueda empieza a filtrar de verdad
-- ============================================================
-- radio_busqueda_km existía desde el principio: se validaba (0.5 a 500), se
-- exponía en la API, se documentaba con ejemplos y el job de descubrimiento
-- (migración 062) lo incrementaba cada vez que un pedido llevaba horas sin
-- ofertas. Pero no aparecía en una sola cláusula WHERE: el aviso de pedido
-- nuevo salía a todos los proveedores de la categoría, estuvieran a tres
-- cuadras o en otra provincia.
--
-- El efecto no era solo ruido: le quitaba al negocio pequeño su única
-- ventaja estructural, que es estar cerca. Y entrenaba a todos a ignorar
-- las notificaciones, porque la mayoría no eran atendibles.
--
-- Recién ahora tiene sentido activarlo: hasta la migración 078 el epicentro
-- era el GPS del equipo, así que filtrar con precisión habría sido filtrar
-- con precisión alrededor del punto equivocado.
--
-- El default baja de 10 (que la app mandaba hardcodeado) a 8 km porque la
-- ampliación automática del job 062 ya funciona una vez que el filtro es
-- real: 8 -> 13 -> 18 km. Conviene arrancar apretado y dejar que el sistema
-- se abra solo si al pedido no le llegan ofertas.
--
-- El índice es parcial sobre direcciones ACTIVO: es el conjunto contra el
-- que se resuelve el bounding box previo al cálculo de haversine (no hay
-- PostGIS en este servicio).
-- ============================================================

BEGIN;

CREATE INDEX IF NOT EXISTS idx_direcciones_coordenadas_activas
    ON direcciones (latitud, longitud)
    WHERE estado = 'ACTIVO';

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'radio_busqueda_km',
        '8'::jsonb,
        'Radio en kilometros, alrededor de la ubicacion del pedido, dentro del cual los negocios reciben el aviso'
    )
ON CONFLICT (clave) DO UPDATE
    SET valor = '8'::jsonb,
        descripcion = EXCLUDED.descripcion,
        updated_at = now();

COMMIT;
