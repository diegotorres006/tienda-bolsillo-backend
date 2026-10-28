-- -----------------------------------------------------------------------------
-- Seed de `parametros_sistema` -- estado consolidado de las migraciones
-- 050, 054, 055, 056, 057, 059, 060, 062, 064, 066, 079, 081, 084 y 104.
--
-- Para repoblar la tabla después de un reset de base de datos. Requiere que
-- la tabla ya exista (la crea la migración 050_parametros_sistema.sql), así
-- que corre las migraciones primero si es una base nueva desde cero.
--
-- ON CONFLICT DO NOTHING: no pisa valores que ya hayan sido editados a mano
-- desde el panel de administración -- solo llena lo que falte.
-- -----------------------------------------------------------------------------

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'cobertura_cuenca',
        '{"lat": -2.8960, "lon": -79.0052, "radius_km": 25.0, "activo": false}'::jsonb,
        'Centro y radio del área de cobertura geográfica del servicio (Cuenca, Ecuador)'
    ),
    (
        'expiracion_solicitud_dias',
        '3'::jsonb,
        'Días por defecto hasta que expira una solicitud si el cliente no especifica fecha_expiracion'
    ),
    (
        'radio_busqueda_km',
        '5'::jsonb,
        'Radio inicial en kilometros, alrededor de la ubicacion del pedido, dentro del cual los negocios reciben el aviso'
    ),
    (
        'reserva_ventana_pago_minutos',
        '60'::jsonb,
        'Minutos que tiene el cliente para pagar tras aceptar una oferta antes de que la reserva se libere y las ofertas competidoras se descongelen'
    ),
    (
        'reserva_aviso_previo_minutos',
        '15'::jsonb,
        'Minutos antes de que venza la ventana de pago en que se avisa al cliente para que alcance a reaccionar'
    ),
    (
        'reserva_sla_confirmacion_minutos',
        '15'::jsonb,
        'Minutos que tiene el proveedor para confirmar un pedido reservado antes de que la reserva se libere y el cliente recupere sus otras ofertas'
    ),
    (
        'entrega_ventana_disputa_horas',
        '48'::jsonb,
        'Horas que tiene el cliente para reclamar tras una entrega probada con codigo, antes de que el pedido se cierre solo'
    ),
    (
        'entrega_ventana_sin_prueba_horas',
        '96'::jsonb,
        'Horas de espera cuando la entrega se registro sin codigo (solo declaracion del proveedor). Estas entregas no se cierran solas: requieren accion del cliente o de soporte'
    ),
    (
        'comision_plataforma_porcentaje',
        '0'::jsonb,
        'Porcentaje del monto del pedido que la plataforma registra como su comision. En 0 no cambia ningun monto; al subirlo, cada transaccion nueva guarda cuanto corresponde a la plataforma'
    ),
    (
        'calificacion_ventana_revelacion_dias',
        '7'::jsonb,
        'Dias que espera una calificacion a que la contraparte califique antes de revelarse igual'
    ),
    (
        'descubrimiento_ampliacion_radio_km',
        '5'::jsonb,
        'Kilometros que se suman al radio en cada ampliacion de un pedido que sigue sin ofertas'
    ),
    (
        'descubrimiento_minutos_sin_ofertas',
        '2'::jsonb,
        'Minutos que un pedido debe llevar sin una sola oferta antes de que el sistema amplie su radio'
    ),
    (
        'descubrimiento_radio_maximo_km',
        '15'::jsonb,
        'Radio maximo en kilometros al que puede llegar un pedido ampliandose'
    ),
    (
        'pago_intentos_max',
        '3'::jsonb,
        'Comprobantes que puede subir el cliente para un mismo pedido antes de que el caso pase a la mesa de ayuda'
    ),
    (
        'pago_sla_validacion_horas',
        '24'::jsonb,
        'Horas que tiene el proveedor para validar o rechazar un comprobante antes de que el caso escale a soporte'
    ),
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
