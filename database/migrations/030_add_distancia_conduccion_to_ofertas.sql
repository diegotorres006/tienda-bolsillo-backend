-- Migración 030: Añadir campos de distancia por conducción a ofertas
--
-- distancia_conduccion_km : distancia real por carretera (modo driving) en kilómetros.
--                           Calculada al crear la oferta vía Google Maps Distance Matrix API.
--                           NULL si aún no fue calculada o si falló la API.
--
-- modo_calculo_distancia  : indica qué método se usó para calcular la distancia.
--                           Valores posibles: 'google_driving' | 'haversine'
--                           Permite distinguir la precisión del dato.

ALTER TABLE ofertas ADD COLUMN IF NOT EXISTS distancia_conduccion_km NUMERIC(8, 3),
                                                                     ADD COLUMN IF NOT EXISTS modo_calculo_distancia VARCHAR(20);