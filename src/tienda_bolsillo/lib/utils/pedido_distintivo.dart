/// Distintivo para diferenciar pedidos de la misma categoría en listados,
/// notificaciones y detalle: `titulo` ya es confiable (lo deriva el
/// backend a partir de la descripción real que escribió el cliente, no de
/// la categoría elegida -- ver `RequestService._derivar_titulo`), así que
/// alcanza con sumarle el número de pedido (`#id`) para que dos pedidos
/// con el mismo título igual queden diferenciables.
String pedidoDistintivo({required int id, required String titulo}) {
  return '$titulo · #$id';
}
