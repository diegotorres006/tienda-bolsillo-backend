-- ============================================================
-- MIGRACIÓN 080 - El radio también decide qué ve el proveedor
-- ============================================================
-- La migración 079 hizo que el radio filtrara el AVISO: push y WebSocket
-- salen solo a los negocios que pueden llegar al pedido. Pero el listado
-- seguía segmentando únicamente por categoría, así que el proveedor de otra
-- provincia no recibía la notificación y sin embargo veía el pedido al
-- entrar a la pantalla, y podía ofertar.
--
-- Eso dejaba al aviso "Sin negocios cerca" mintiéndole al cliente en la
-- dirección contraria: le decíamos que nadie lo vería cuando en realidad
-- todo el rubro podía verlo navegando. Y le devolvía al negocio grande y
-- lejano la ventaja que la 079 quiso quitarle.
--
-- El índice es el espejo del que creó la 079 sobre direcciones. Aquel
-- resuelve el sentido pedido -> proveedores (a quién le aviso); este
-- resuelve el sentido proveedor -> pedidos (qué le muestro), que es el que
-- necesita el listado paginado.
--
-- Parcial sobre ACTIVO porque el listado del proveedor no ofrece pedidos
-- cerrados, aceptados ni expirados: los demás estados nunca entran al
-- bounding box.
-- ============================================================

BEGIN;

CREATE INDEX IF NOT EXISTS idx_solicitudes_coordenadas_activas
    ON solicitudes (latitud, longitud)
    WHERE estado = 'ACTIVO';

COMMIT;
