-- -----------------------------------------------------------------------------
-- 1. INSERTAR SECTORES
-- -----------------------------------------------------------------------------
INSERT INTO
    sectores (nombre)
VALUES
    ('PRODUCTOS'),
    ('SERVICIOS') ON CONFLICT DO NOTHING;

-- =============================================================================
--2 INSERTAR CATEGORIAS PRODUCTOS Y SERVICIOS
-- =============================================================================
INSERT INTO
    categorias (sector_id, nombre, descripcion, estado)
VALUES
    -- PRODUCTOS (sector_id = 1)
    (
        1,
        'Hogar y Construcción',
        'Deposito y ferretería de obra gris, Alamacén de acabados, herramienta para la construcción, material eléctrico, techos, pisos y cielo raso, hidrosanitario y tubería',
        'ACTIVO'
    ),
    (
        1,
        'Tecnología y Electrónica',
        'Componentes, celulares, electrónica de consumo, domótica, seguridad y equipo informático, cable estructurado, accesos y control automatizado',
        'ACTIVO'
    ),
    (
        1,
        'Negocio de barrio y micromercado',
        'Tienda, micro mercado, bazar, papelería y copiadora, comisariato, bodega, depósito, kiosko, bar, frutería, carnes y mariscos, panadería y pastelería, heladería, licorería,',
        'ACTIVO'
    ),
    (
        1,
        'Comercio y Electrodomésticos',
        'Almacen de Línea Blanca, Repuestos para electrodomésticos, equipo de sonido, TV, muebles para sala, comedor, dormitorio y equipamiento del hogar, utencilios de cocina y limpieza airecondicionado y calefacción,',
        'ACTIVO'
    ),
    (
        1,
        'Salud y Nutrición',
        'Farmacia, botica, centro naturista, insumo odontológico, centro nutricional, equipo e instrumental médico, dispositivos para rehabilitación',
        'ACTIVO'
    ),
    (
        1,
        'Agropecuaria, Veterinaria y Producción en Granja',
        'Clínica, Insumo veterinario y  agropecuario, tiendas PET, viveros y productos de jardín, herramientas agrícolas motorizadas y manuales, motobombas y sistemas de riego, estructuras y plástico para invernaderos, Implementos agropecuarios',
        'ACTIVO'
    ),
    (
        1,
        'Booutique y Implemento Deportivo',
        'Almacén de ropa, Zapatería, Boutique, Perfumería, Tienda de moda, Joyería, Tienda de Camping, Implementos deportivos, Ropa y calzado de trabajo, Tienda artesanal y souvenirs, maletería,',
        'ACTIVO'
    ),
    (
        1,
        'Vehículos y Repuesto',
        'Consecionarios y patio de vehículos, autorepuesto, accesorio  y partes para auto, camión, moto y bicicleta, maquinaria agricola, equipo pesado y motores estacionarios,',
        'ACTIVO'
    ),
    (
        1,
        'Terminados del hogar',
        'Tableros y cortes, almacén de accesorios para madera, estructura de aluminio y vidrio, cortinas y pérgola, chimeneas, pisos y cerámicos, pinturas y aditivos, baños y griferías, mesones. Iluminación decorativa y exteriores, climatización',
        'ACTIVO'
    ),
    (
        1,
        'Otro',
        'Describir tipo de producto de consumo masivo para el hogar, trabajo y recreación',
        'ACTIVO'
    ),
    -- SERVICIOS (sector_id = 2)
    (
        2,
        'Servicio legal y Auxilio Mecánico',
        'Asistencia Jurídica, Asistencia mecánica, Alquiler de grúa, Seguro de vida y contra accidentes, Ambulancia, Servicio exequial',
        'ACTIVO'
    ),
    (
        2,
        'Servicio de Instalación, Mantenimiento, alquiler de equipo herramienta',
        'Maestro de la construcción, Instalación, mantenimiento y reparación en electricidad, gasfitería, pintura, techos, alquiler de andamio, herramienta y equipo pesado',
        'ACTIVO'
    ),
    (
        2,
        'Servicio médico, Laboratorio, Emergencia y Cuidados',
        'Consulta, exámenes deambulatorios, fisioterapia, enfermería, rehabilitación, cuidados de la vida',
        'ACTIVO'
    ),
    (
        2,
        'Mecánica automotriz, Moto
 y Bicicleta',
        'Taller de Mecánica y lubricadora, vulcanizadora, lavadora de vehículos, latonería y centro de servicio automotriz',
        'ACTIVO'
    ),
    (
        2,
        ' Servicio de veterinaria y mascotas',
        'Clínica veterinaria, exámenes clínicos, hospedería de mascotas, escuela PET y entrenamiento, cremación',
        'ACTIVO'
    ),
    (
        2,
        'Servicio técnico de celulares y computadores',
        'Reparación y actualización de celulares, tablet, laptop, computador, impresora, copiadoras y equipos e insumos de oficina',
        'ACTIVO'
    ),
    (
        2,
        'Seguridad y Control',
        'Seguridad armada, seguridad electrónica y mantenimiento de sistemas de alarmas, contra incendios y custodia',
        'ACTIVO'
    ),
    (
        2,
        'Deportes y Entrenamiento Físico',
        'Gimnasio, Fitness GYM, escuelas de entrenamiento, Entrenador especializado, Guía deportiva, rehabilitación física,',
        'ACTIVO'
    ),
    (
        2,
        'Lavandería, Limpieza y Mudanza',
        'Lavandería de ropa, Reparación y costura, Servicio de limpieza del hogar y construcción, servicio de mudanza y traslado,',
        'ACTIVO'
    );

-- =============================================================================
--3 INSERTAR PROVEEDORES_CATEGORIAS
-- =============================================================================
INSERT INTO
    proveedor_categoria (proveedor_id, categoria_id)
VALUES
    (1, 1),
    (1, 12),
    (2, 2),
    (3, 3),
    (4, 4),
    (4, 12),
    (5, 5) ON CONFLICT DO NOTHING;