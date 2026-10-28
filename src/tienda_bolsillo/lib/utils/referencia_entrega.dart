/// Validación de la referencia de entrega — espejo de
/// `utils/referencia_entrega.py` en el backend, que es la autoridad real.
///
/// Un pedido ya no lleva provincia/cantón/parroquia y las calles son
/// opcionales: el punto del mapa más este texto es todo lo que tiene el
/// repartidor para los últimos 50 metros. Sin esto el campo se llena con "."
/// y la entrega falla igual, con el formulario en verde.
library;

const int minLongitudReferencia = 10;
const int maxLongitudReferencia = 1000;

const String mensajeReferenciaInvalida =
    'Describe la referencia de entrega con más detalle.';

final RegExp _tieneLetra = RegExp(r'[a-zA-ZáéíóúüñÁÉÍÓÚÜÑ]');

/// Retorna `null` si la referencia sirve, o el mensaje de error si no.
String? validarReferenciaEntrega(String? valor) {
  final referencia = (valor ?? '')
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .join(' ');

  if (referencia.length < minLongitudReferencia) {
    return mensajeReferenciaInvalida;
  }
  if (!_tieneLetra.hasMatch(referencia)) return mensajeReferenciaInvalida;

  // "aaaaaaaaaa" y "..........": pasan el largo mínimo sin decir nada.
  if (referencia.replaceAll(' ', '').split('').toSet().length < 4) {
    return mensajeReferenciaInvalida;
  }

  // Una sola palabra tampoco alcanza para ubicar una puerta.
  if (referencia.split(' ').where((p) => p.length >= 2).length < 2) {
    return mensajeReferenciaInvalida;
  }

  return null;
}
