import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';

/// Lee los topes que el backend impone a los formularios.
///
/// La app podría hardcodearlos, pero entonces subir el máximo de fotos de un
/// pedido exigiría publicar una versión nueva. El servidor los verifica
/// igual: esto solo sirve para avisar antes y no después de subir.
class AppConfigService {
  final http.Client _client;
  final String _baseUrl;

  AppConfigService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  /// Devuelve null si no se pudo consultar: quien llama se queda con su
  /// valor por defecto en vez de bloquear el formulario.
  Future<int?> pedidoImagenesMax() => _leerEntero('pedido_imagenes_max');

  Future<int?> ofertaImagenesMax() => _leerEntero('oferta_imagenes_max');

  Future<int?> _leerEntero(String clave) async {
    try {
      final response = await _client
          .get(Uri.parse('$_baseUrl/app-config'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final valor = data[clave];
      return valor is int ? valor : int.tryParse(valor?.toString() ?? '');
    } catch (_) {
      return null;
    }
  }

  void dispose() => _client.close();
}
