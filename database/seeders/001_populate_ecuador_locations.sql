-- =============================================
-- POBLADO DE DATOS: PROVINCIAS
-- Nota: Se fuerzan los IDs para coincidir con el Código Geográfico
-- Azuay (ID 1) se inserta como 'ACTIVO', el resto 'INACTIVO'
-- =============================================

INSERT INTO "provincias" ("id", "nombre", "estado") VALUES
(1, 'Azuay', 'ACTIVO'),
(2, 'Bolívar', 'INACTIVO'),
(3, 'Cañar', 'INACTIVO'),
(4, 'Carchi', 'INACTIVO'),
(5, 'Cotopaxi', 'INACTIVO'),
(6, 'Chimborazo', 'INACTIVO'),
(7, 'El Oro', 'INACTIVO'),
(8, 'Esmeraldas', 'INACTIVO'),
(9, 'Guayas', 'INACTIVO'),
(10, 'Imbabura', 'INACTIVO'),
(11, 'Loja', 'INACTIVO'),
(12, 'Los Ríos', 'INACTIVO'),
(13, 'Manabí', 'INACTIVO'),
(14, 'Morona Santiago', 'INACTIVO'),
(15, 'Napo', 'INACTIVO'),
(16, 'Pastaza', 'INACTIVO'),
(17, 'Pichincha', 'INACTIVO'),
(18, 'Tungurahua', 'INACTIVO'),
(19, 'Zamora Chinchipe', 'INACTIVO'),
(20, 'Galápagos', 'INACTIVO'),
(21, 'Sucumbíos', 'INACTIVO'),
(22, 'Orellana', 'INACTIVO'),
(23, 'Santo Domingo de los Tsáchilas', 'INACTIVO'),
(24, 'Santa Elena', 'INACTIVO');

-- Actualizar la secuencia de la tabla provincias
SELECT setval('provincias_id_seq', (SELECT MAX(id) FROM "provincias"));


-- =============================================
-- POBLADO DE DATOS: CANTONES
-- Nota: Cuenca (ID Prov 1) se inserta como 'ACTIVO', el resto 'INACTIVO'
-- =============================================

INSERT INTO "cantones" ("provincia_id", "nombre", "estado") VALUES
-- 01 AZUAY
(1, 'Cuenca', 'ACTIVO'),
(1, 'Girón', 'INACTIVO'),
(1, 'Gualaceo', 'INACTIVO'),
(1, 'Nabón', 'INACTIVO'),
(1, 'Paute', 'INACTIVO'),
(1, 'Pucará', 'INACTIVO'),
(1, 'San Fernando', 'INACTIVO'),
(1, 'Santa Isabel', 'INACTIVO'),
(1, 'Sigsig', 'INACTIVO'),
(1, 'Oña', 'INACTIVO'),
(1, 'Chordeleg', 'INACTIVO'),
(1, 'El Pan', 'INACTIVO'),
(1, 'Sevilla de Oro', 'INACTIVO'),
(1, 'Guachapala', 'INACTIVO'),
(1, 'Camilo Ponce Enriquez', 'INACTIVO'),

-- 02 BOLIVAR
(2, 'Guaranda', 'INACTIVO'),
(2, 'Chillanes', 'INACTIVO'),
(2, 'Chimbo', 'INACTIVO'),
(2, 'Echeandía', 'INACTIVO'),
(2, 'San Miguel', 'INACTIVO'),
(2, 'Caluma', 'INACTIVO'),
(2, 'Las Naves', 'INACTIVO'),

-- 03 CAÑAR
(3, 'Azogues', 'INACTIVO'),
(3, 'Biblián', 'INACTIVO'),
(3, 'Cañar', 'INACTIVO'),
(3, 'La Troncal', 'INACTIVO'),
(3, 'El Tambo', 'INACTIVO'),
(3, 'Déleg', 'INACTIVO'),
(3, 'Suscal', 'INACTIVO'),

-- 04 CARCHI
(4, 'Tulcán', 'INACTIVO'),
(4, 'Bolívar', 'INACTIVO'),
(4, 'Espejo', 'INACTIVO'),
(4, 'Mira', 'INACTIVO'),
(4, 'Montúfar', 'INACTIVO'),
(4, 'San Pedro de Huaca', 'INACTIVO'),

-- 05 COTOPAXI
(5, 'Latacunga', 'INACTIVO'),
(5, 'La Maná', 'INACTIVO'),
(5, 'Pangua', 'INACTIVO'),
(5, 'Pujilí', 'INACTIVO'),
(5, 'Salcedo', 'INACTIVO'),
(5, 'Saquisilí', 'INACTIVO'),
(5, 'Sigchos', 'INACTIVO'),

-- 06 CHIMBORAZO
(6, 'Riobamba', 'INACTIVO'),
(6, 'Alausí', 'INACTIVO'),
(6, 'Colta', 'INACTIVO'),
(6, 'Chambo', 'INACTIVO'),
(6, 'Chunchi', 'INACTIVO'),
(6, 'Guamote', 'INACTIVO'),
(6, 'Guano', 'INACTIVO'),
(6, 'Pallatanga', 'INACTIVO'),
(6, 'Penipe', 'INACTIVO'),
(6, 'Cumandá', 'INACTIVO'),

-- 07 EL ORO
(7, 'Machala', 'INACTIVO'),
(7, 'Arenillas', 'INACTIVO'),
(7, 'Atahualpa', 'INACTIVO'),
(7, 'Balsas', 'INACTIVO'),
(7, 'Chilla', 'INACTIVO'),
(7, 'El Guabo', 'INACTIVO'),
(7, 'Huaquillas', 'INACTIVO'),
(7, 'Marcabelí', 'INACTIVO'),
(7, 'Pasaje', 'INACTIVO'),
(7, 'Piñas', 'INACTIVO'),
(7, 'Portovelo', 'INACTIVO'),
(7, 'Santa Rosa', 'INACTIVO'),
(7, 'Zaruma', 'INACTIVO'),
(7, 'Las Lajas', 'INACTIVO'),

-- 08 ESMERALDAS
(8, 'Esmeraldas', 'INACTIVO'),
(8, 'Eloy Alfaro', 'INACTIVO'),
(8, 'Muisne', 'INACTIVO'),
(8, 'Quinindé', 'INACTIVO'),
(8, 'San Lorenzo', 'INACTIVO'),
(8, 'Atacames', 'INACTIVO'),
(8, 'Rioverde', 'INACTIVO'),
(8, 'La Concordia', 'INACTIVO'),

-- 09 GUAYAS
(9, 'Guayaquil', 'INACTIVO'),
(9, 'Alfredo Baquerizo Moreno', 'INACTIVO'),
(9, 'Balao', 'INACTIVO'),
(9, 'Balzar', 'INACTIVO'),
(9, 'Colimes', 'INACTIVO'),
(9, 'Daule', 'INACTIVO'),
(9, 'Durán', 'INACTIVO'),
(9, 'El Empalme', 'INACTIVO'),
(9, 'El Triunfo', 'INACTIVO'),
(9, 'Milagro', 'INACTIVO'),
(9, 'Naranjal', 'INACTIVO'),
(9, 'Naranjito', 'INACTIVO'),
(9, 'Palestina', 'INACTIVO'),
(9, 'Pedro Carbo', 'INACTIVO'),
(9, 'Samborondón', 'INACTIVO'),
(9, 'Santa Lucía', 'INACTIVO'),
(9, 'Salitre', 'INACTIVO'),
(9, 'Yaguachi', 'INACTIVO'),
(9, 'Playas', 'INACTIVO'),
(9, 'Simón Bolívar', 'INACTIVO'),
(9, 'Coronel Marcelino Maridueña', 'INACTIVO'),
(9, 'Lomas de Sargentillo', 'INACTIVO'),
(9, 'Nobol', 'INACTIVO'),
(9, 'General Antonio Elizalde', 'INACTIVO'),
(9, 'Isidro Ayora', 'INACTIVO'),

-- 10 IMBABURA
(10, 'Ibarra', 'INACTIVO'),
(10, 'Antonio Ante', 'INACTIVO'),
(10, 'Cotacachi', 'INACTIVO'),
(10, 'Otavalo', 'INACTIVO'),
(10, 'Pimampiro', 'INACTIVO'),
(10, 'San Miguel de Urcuquí', 'INACTIVO'),

-- 11 LOJA
(11, 'Loja', 'INACTIVO'),
(11, 'Calvas', 'INACTIVO'),
(11, 'Catamayo', 'INACTIVO'),
(11, 'Celica', 'INACTIVO'),
(11, 'Chaguarpamba', 'INACTIVO'),
(11, 'Espíndola', 'INACTIVO'),
(11, 'Gonzanamá', 'INACTIVO'),
(11, 'Macará', 'INACTIVO'),
(11, 'Paltas', 'INACTIVO'),
(11, 'Puyango', 'INACTIVO'),
(11, 'Saraguro', 'INACTIVO'),
(11, 'Sozoranga', 'INACTIVO'),
(11, 'Zapotillo', 'INACTIVO'),
(11, 'Pindal', 'INACTIVO'),
(11, 'Quilanga', 'INACTIVO'),
(11, 'Olmedo', 'INACTIVO'),

-- 12 LOS RIOS
(12, 'Babahoyo', 'INACTIVO'),
(12, 'Baba', 'INACTIVO'),
(12, 'Montalvo', 'INACTIVO'),
(12, 'Puebloviejo', 'INACTIVO'),
(12, 'Quevedo', 'INACTIVO'),
(12, 'Urdaneta', 'INACTIVO'),
(12, 'Ventanas', 'INACTIVO'),
(12, 'Vinces', 'INACTIVO'),
(12, 'Palenque', 'INACTIVO'),
(12, 'Buena Fé', 'INACTIVO'),
(12, 'Valencia', 'INACTIVO'),
(12, 'Mocache', 'INACTIVO'),
(12, 'Quinsaloma', 'INACTIVO'),

-- 13 MANABI
(13, 'Portoviejo', 'INACTIVO'),
(13, 'Bolívar', 'INACTIVO'),
(13, 'Chone', 'INACTIVO'),
(13, 'El Carmen', 'INACTIVO'),
(13, 'Flavio Alfaro', 'INACTIVO'),
(13, 'Jipijapa', 'INACTIVO'),
(13, 'Junín', 'INACTIVO'),
(13, 'Manta', 'INACTIVO'),
(13, 'Montecristi', 'INACTIVO'),
(13, 'Paján', 'INACTIVO'),
(13, 'Pichincha', 'INACTIVO'),
(13, 'Rocafuerte', 'INACTIVO'),
(13, 'Santa Ana', 'INACTIVO'),
(13, 'Sucre', 'INACTIVO'),
(13, 'Tosagua', 'INACTIVO'),
(13, '24 de Mayo', 'INACTIVO'),
(13, 'Pedernales', 'INACTIVO'),
(13, 'Olmedo', 'INACTIVO'),
(13, 'Puerto López', 'INACTIVO'),
(13, 'Jama', 'INACTIVO'),
(13, 'Jaramijó', 'INACTIVO'),
(13, 'San Vicente', 'INACTIVO'),

-- 14 MORONA SANTIAGO
(14, 'Morona', 'INACTIVO'),
(14, 'Gualaquiza', 'INACTIVO'),
(14, 'Limón Indanza', 'INACTIVO'),
(14, 'Palora', 'INACTIVO'),
(14, 'Santiago', 'INACTIVO'),
(14, 'Sucúa', 'INACTIVO'),
(14, 'Huamboya', 'INACTIVO'),
(14, 'San Juan Bosco', 'INACTIVO'),
(14, 'Taisha', 'INACTIVO'),
(14, 'Logroño', 'INACTIVO'),
(14, 'Pablo Sexto', 'INACTIVO'),
(14, 'Tiwintza', 'INACTIVO'),

-- 15 NAPO
(15, 'Tena', 'INACTIVO'),
(15, 'Archidona', 'INACTIVO'),
(15, 'El Chaco', 'INACTIVO'),
(15, 'Quijos', 'INACTIVO'),
(15, 'Carlos J. Arosemena', 'INACTIVO'),

-- 16 PASTAZA
(16, 'Pastaza', 'INACTIVO'),
(16, 'Mera', 'INACTIVO'),
(16, 'Santa Clara', 'INACTIVO'),
(16, 'Arajuno', 'INACTIVO'),

-- 17 PICHINCHA
(17, 'Distrito Metropolitano de Quito', 'INACTIVO'),
(17, 'Cayambe', 'INACTIVO'),
(17, 'Mejía', 'INACTIVO'),
(17, 'Pedro Moncayo', 'INACTIVO'),
(17, 'Rumiñahui', 'INACTIVO'),
(17, 'San Miguel de los Bancos', 'INACTIVO'),
(17, 'Pedro Vicente Maldonado', 'INACTIVO'),
(17, 'Puerto Quito', 'INACTIVO'),

-- 18 TUNGURAHUA
(18, 'Ambato', 'INACTIVO'),
(18, 'Baños', 'INACTIVO'),
(18, 'Cevallos', 'INACTIVO'),
(18, 'Mocha', 'INACTIVO'),
(18, 'Patate', 'INACTIVO'),
(18, 'Quero', 'INACTIVO'),
(18, 'San Pedro de Pelileo', 'INACTIVO'),
(18, 'Santiago de Pillaro', 'INACTIVO'),
(18, 'Tisaleo', 'INACTIVO'),

-- 19 ZAMORA CHINCHIPE
(19, 'Zamora', 'INACTIVO'),
(19, 'Chinchipe', 'INACTIVO'),
(19, 'Nangaritza', 'INACTIVO'),
(19, 'Yacuambi', 'INACTIVO'),
(19, 'Yantzaza', 'INACTIVO'),
(19, 'El Pangui', 'INACTIVO'),
(19, 'Centinela del Cóndor', 'INACTIVO'),
(19, 'Palanda', 'INACTIVO'),
(19, 'Paquisha', 'INACTIVO'),

-- 20 GALAPAGOS
(20, 'San Cristobal', 'INACTIVO'),
(20, 'Isabela', 'INACTIVO'),
(20, 'Santa Cruz', 'INACTIVO'),

-- 21 SUCUMBIOS
(21, 'Lago Agrio', 'INACTIVO'),
(21, 'Gonzalo Pizarro', 'INACTIVO'),
(21, 'Putumayo', 'INACTIVO'),
(21, 'Shushufindi', 'INACTIVO'),
(21, 'Sucumbíos', 'INACTIVO'),
(21, 'Cascales', 'INACTIVO'),
(21, 'Cuyabeno', 'INACTIVO'),

-- 22 ORELLANA
(22, 'Francisco de Orellana', 'INACTIVO'),
(22, 'Aguarico', 'INACTIVO'),
(22, 'La Joya de los Sachas', 'INACTIVO'),
(22, 'Loreto', 'INACTIVO'),

-- 23 SANTO DOMINGO
(23, 'Santo Domingo', 'INACTIVO'),

-- 24 SANTA ELENA
(24, 'Santa Elena', 'INACTIVO'),
(24, 'La Libertad', 'INACTIVO'),
(24, 'Salinas', 'INACTIVO');

-- =============================================
-- POBLADO DE DATOS: PARROQUIAS (CANTON CUENCA - ID 1)
-- PARROQUIAS RURALES (INACTIVO)
-- PARROQUIAS URBANAS (ACTIVO)
-- =============================================

INSERT INTO "parroquias" ("canton_id", "nombre", "estado") VALUES
-- PARROQUIAS RURALES
(1, 'Baños', 'INACTIVO'),
(1, 'Chaucha', 'INACTIVO'),
(1, 'Checa', 'INACTIVO'),
(1, 'Chiquintad', 'INACTIVO'),
(1, 'Cumbe', 'INACTIVO'),
(1, 'El Valle', 'INACTIVO'),
(1, 'Llacao', 'INACTIVO'),
(1, 'Molleturo', 'INACTIVO'),
(1, 'Nulti', 'INACTIVO'),
(1, 'Octavio Cordero Palacios', 'INACTIVO'),
(1, 'Paccha', 'INACTIVO'),
(1, 'Quingeo', 'INACTIVO'),
(1, 'Ricaurte', 'INACTIVO'),
(1, 'San Joaquín', 'INACTIVO'),
(1, 'Santa Ana', 'INACTIVO'),
(1, 'Sayausí', 'INACTIVO'),
(1, 'Sidcay', 'INACTIVO'),
(1, 'Sinincay', 'INACTIVO'),
(1, 'Tarqui', 'INACTIVO'),
(1, 'Turi', 'INACTIVO'),
(1, 'Victoria del Portete', 'INACTIVO'),

-- PARROQUIAS URBANAS
(1, 'Bellavista', 'ACTIVO'),
(1, 'Cañaribamba', 'ACTIVO'),
(1, 'El Batán', 'ACTIVO'),
(1, 'El Sagrario', 'ACTIVO'),
(1, 'El Vecino', 'ACTIVO'),
(1, 'Gil Ramírez Dávalos', 'ACTIVO'),
(1, 'Hermano Miguel', 'ACTIVO'),
(1, 'Huayna Cápac', 'ACTIVO'),
(1, 'Machángara', 'ACTIVO'),
(1, 'Monay', 'ACTIVO'),
(1, 'San Blas', 'ACTIVO'),
(1, 'San Sebastián', 'ACTIVO'),
(1, 'Sucre', 'ACTIVO'),
(1, 'Totoracocha', 'ACTIVO'),
(1, 'Yanuncay', 'ACTIVO');

