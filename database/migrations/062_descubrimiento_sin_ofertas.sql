-- =============================================================================
-- MIGRACION 062 - DESCUBRIMIENTO: EL PEDIDO SIN OFERTAS NO MUERE EN SILENCIO
-- =============================================================================
-- Un pedido que nadie ofertaba simplemente expiraba: sin aviso al cliente, sin
-- reintento y sin que el sistema hiciera nada por conseguirle ofertas. El
-- cliente se enteraba entrando a la app y encontrando su pedido vencido.
--
-- Ahora, antes de rendirse, el radio se amplia solo y se vuelve a notificar a
-- los proveedores que entran en la nueva franja. El contador limita cuantas
-- veces: ampliar sin techo terminaria ofreciendo el pedido a negocios
-- demasiado lejos como para atenderlo.
-- =============================================================================

BEGIN;

ALTER TABLE solicitudes
    ADD COLUMN IF NOT EXISTS radio_ampliado_veces INTEGER NOT NULL DEFAULT 0;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'descubrimiento_ampliacion_radio_km',
        '5'::jsonb,
        'Kilometros que se suman al radio de busqueda cada vez que un pedido lleva demasiado sin recibir ofertas'
    ),
    (
        'descubrimiento_ampliaciones_max',
        '2'::jsonb,
        'Cuantas veces se puede ampliar el radio de un mismo pedido antes de dejar de intentarlo'
    ),
    (
        'descubrimiento_horas_sin_ofertas',
        '12'::jsonb,
        'Horas que un pedido debe llevar sin una sola oferta antes de que el sistema amplie su radio'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
