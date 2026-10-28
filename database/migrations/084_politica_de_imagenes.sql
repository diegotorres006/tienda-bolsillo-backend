-- ============================================================
-- MIGRACIÓN 084 - Cuántas imágenes admite un pedido y una oferta
-- ============================================================
-- Hasta acá cada pantalla que sube una foto traía sus propios números de
-- resolución y calidad (siete combinaciones distintas, ninguna compartida) y
-- ningún endpoint verificaba nada: `foto_base64` exigía `min_length=100` y
-- nada más, así que el peso de lo que entraba a la base dependía de por
-- dónde había entrado.
--
-- El formato y el peso por imagen quedan en código (utils/imagen_policy.py y
-- su espejo lib/utils/image_policy.dart) porque tienen que moverse en el
-- mismo despliegue: bajar el techo por DB sin actualizar la app no ahorraría
-- espacio, solo haría que la app subiera fotos que el servidor rechaza.
--
-- Lo que sí entra acá es el conteo, que es una decisión de producto y no
-- tiene espejo en el cliente: la app pregunta cuántas fotos puede mandar en
-- vez de suponerlo, así que subir el máximo de un pedido no exige publicar
-- una versión nueva.
--
-- `imagenes_dias_retencion` lo lee el job de limpieza y no aplica todavía;
-- se siembra acá para que las tres claves de la política nazcan juntas y no
-- haya que tocar `parametros_sistema` otra vez en la fase del job.
-- ============================================================

BEGIN;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'pedido_imagenes_max',
        '10'::jsonb,
        'Cuántas fotos puede adjuntar el cliente a un mismo pedido'
    ),
    (
        'oferta_imagenes_max',
        '5'::jsonb,
        'Cuántas fotos puede adjuntar el proveedor a una misma oferta'
    ),
    (
        'imagenes_dias_retencion',
        '90'::jsonb,
        'Días que se conservan las fotos de un pedido cancelado o expirado antes de que el job de limpieza las libere'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
