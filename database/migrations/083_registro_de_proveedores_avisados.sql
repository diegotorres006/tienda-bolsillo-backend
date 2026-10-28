-- ============================================================
-- MIGRACIÓN 083 - A quién se le avisó, registrado en vez de deducido
-- ============================================================
-- ampliar_radio_sin_ofertas arma la franja nueva como "los que están dentro
-- del radio nuevo menos los que están dentro del viejo", y calcula los dos
-- conjuntos en el momento de ampliar, con los interruptores tal como estén
-- entonces.
--
-- El proveedor que tenía la recepción apagada cuando el pedido se publicó no
-- recibió el aviso, pero geográficamente siempre estuvo dentro del radio
-- viejo: si la enciende después, la siguiente ampliación lo clasifica como
-- "ya alcanzado" y nunca le suena ese pedido. No queda ciego (el pedido sí
-- le aparece en su listado), pero pierde el aviso, que es lo que lo haría
-- llegar primero.
--
-- Registrar el envío en vez de reconstruirlo de la geometría arregla eso y
-- de paso hace el aviso idempotente: el job corre cada minuto y hoy nada
-- impide que un reintento vuelva a notificar a la misma franja.
--
-- El backfill siembra los pedidos ACTIVO con quien hoy cae dentro de su
-- radio, replicando el mismo predicado que usa el servicio (categoría +
-- los tres apagados + haversine). Sin él, la primera ampliación después del
-- despliegue le volvería a sonar a todo el mundo. La contra, asumida: para
-- los pedidos que ya están vivos se estampa la aproximación geométrica, así
-- que el hueco sobrevive en ellos y se cierra recién con los pedidos nuevos.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS solicitudes_proveedores_avisados (
    id              SERIAL PRIMARY KEY,
    solicitud_id    INTEGER NOT NULL REFERENCES solicitudes(id) ON DELETE CASCADE,
    usuario_id      INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    created_at      TIMESTAMP NOT NULL DEFAULT now(),
    CONSTRAINT uq_solicitud_proveedor_avisado UNIQUE (solicitud_id, usuario_id)
);

COMMENT ON TABLE solicitudes_proveedores_avisados IS
    'Un renglón por cada push NEW_REQUEST que salió. La ampliación de radio avisa solo a quien no figura acá; republicar borra los renglones del pedido para que la vuelta nueva pueda avisar otra vez.';

-- Se guarda el usuario y no el proveedor porque el destinatario del push es
-- el usuario: es la clave con la que trabajan usuarios_proveedores_en_radio
-- y el envío, y traducirla de ida y vuelta solo agregaría un join.
CREATE INDEX IF NOT EXISTS idx_avisados_solicitud
    ON solicitudes_proveedores_avisados (solicitud_id);

INSERT INTO solicitudes_proveedores_avisados (solicitud_id, usuario_id)
SELECT DISTINCT s.id, u.id
FROM solicitudes s
JOIN (
    -- Las dos procedencias de categoría que mira el servicio: la tabla
    -- puente y la columna legacy de la propia solicitud.
    SELECT solicitud_id, categoria_id FROM solicitud_categoria
    UNION
    SELECT id, categoria_id FROM solicitudes WHERE categoria_id IS NOT NULL
) cat ON cat.solicitud_id = s.id
JOIN proveedor_categoria pc ON pc.categoria_id = cat.categoria_id
JOIN proveedores p          ON p.id = pc.proveedor_id
JOIN usuarios u             ON u.id = p.usuario_id
JOIN locales_proveedor l    ON l.proveedor_id = p.id
JOIN direcciones d          ON d.local_proveedor_id = l.id
WHERE s.estado = 'ACTIVO'
  AND d.estado = 'ACTIVO'::estado_direccion_enum
  AND l.estado IS DISTINCT FROM 'INACTIVO'::estado_local_enum
  AND l.activo_recibir_solicitudes IS DISTINCT FROM false
  AND u.estado IS DISTINCT FROM 'INACTIVO'::estado_usuario_enum
  AND u.estado IS DISTINCT FROM 'SUSPENDIDO_VOLUNTARIO'::estado_usuario_enum
  AND d.latitud IS NOT NULL
  AND d.longitud IS NOT NULL
  -- Mismo haversine que dentro_del_radio, con el mismo radio terrestre.
  AND 2 * 6371.0 * asin(sqrt(
          power(sin((radians(d.latitud::float) - radians(s.latitud::float)) / 2), 2)
          + cos(radians(s.latitud::float)) * cos(radians(d.latitud::float))
            * power(sin((radians(d.longitud::float) - radians(s.longitud::float)) / 2), 2)
      )) <= s.radio_busqueda_km::float
ON CONFLICT (solicitud_id, usuario_id) DO NOTHING;

COMMIT;
