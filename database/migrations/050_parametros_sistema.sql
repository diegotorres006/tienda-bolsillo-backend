-- ============================================================
-- MIGRACIÓN 050 - Parámetros de sistema (tabla clave-valor genérica)
-- ============================================================
-- Varios valores de negocio vivían como constantes de código sin ninguna
-- forma de cambiarlos sin un deploy: la cobertura geográfica (Cuenca,
-- lat/lon/radio hardcodeados en utils/location_validation.py), y la
-- expiración por defecto de una solicitud, que además estaba DUPLICADA
-- como literal `timedelta(days=3)` en dos archivos distintos
-- (request_repository.py y request_service.py) -- un bug de consistencia
-- latente, no solo rigidez.
--
-- Esta tabla generaliza el patrón que ya probamos con "planes" (valor de
-- negocio editable en DB sin deploy), pero como clave-valor genérico para
-- no necesitar una tabla/migración nueva por cada parámetro futuro. JSONB
-- permite valores compuestos (ej. cobertura = lat+lon+radio en una fila)
-- sin cambiar el esquema.
--
-- Protegida con el recurso CLAD "configuracion_sistema", que ya existía
-- en la matriz de permisos (permissions.py) para ADMIN_PLATAFORMA con
-- acceso completo, sin usarse todavía.
-- ============================================================

BEGIN;

CREATE TABLE parametros_sistema (
    id SERIAL PRIMARY KEY,
    clave VARCHAR(100) NOT NULL UNIQUE,
    valor JSONB NOT NULL,
    descripcion VARCHAR(255),
    actualizado_por_usuario_id INTEGER REFERENCES usuarios(id),
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    updated_at TIMESTAMP NOT NULL DEFAULT now()
);

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'cobertura_cuenca',
        '{"lat": -2.8960, "lon": -79.0052, "radius_km": 25.0}'::jsonb,
        'Centro y radio del área de cobertura geográfica del servicio (Cuenca, Ecuador)'
    ),
    (
        'expiracion_solicitud_dias',
        '3'::jsonb,
        'Días por defecto hasta que expira una solicitud si el cliente no especifica fecha_expiracion'
    ),
    (
        'radio_busqueda_km',
        '5.00'::jsonb,
        'Radio de búsqueda por defecto (km) para encontrar proveedores cercanos a una solicitud'
    );

COMMIT;
