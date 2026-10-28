import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/service/image_service.dart';

/// Baja los bytes de un endpoint que sirve la imagen en binario.
///
/// Los cinco endpoints de imagen devuelven lo mismo —bytes con su
/// Content-Type— y fallan igual, así que el manejo de estados vivía repetido
/// en cada servicio. Antes cada uno además decodificaba base64 por su cuenta,
/// y solo algunos se acordaban de quitar el prefijo `data:`.
Future<Uint8List> fetchImageBytes(http.Client client, Uri uri) async {
  final http.Response response;
  try {
    response = await client
        .get(uri)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw ImageException(
            'Tiempo de espera agotado. Intenta de nuevo.',
          ),
        );
  } on ImageException {
    rethrow;
  } catch (e) {
    throw ImageException('Error de conexión: $e');
  }

  if (response.statusCode == 200) return response.bodyBytes;

  switch (response.statusCode) {
    case 401:
      throw ImageException(
        'Sesión expirada. Inicia sesión nuevamente.',
        statusCode: 401,
      );
    case 403:
      throw ImageException(
        'No tienes permiso para ver esta imagen.',
        statusCode: 403,
      );
    case 404:
      throw ImageException('Imagen no encontrada.', statusCode: 404);
    default:
      if (response.statusCode >= 500) {
        throw ImageException(
          'Error del servidor. Intenta más tarde.',
          statusCode: response.statusCode,
        );
      }
      throw ImageException(
        'Error al obtener imagen: HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
  }
}
