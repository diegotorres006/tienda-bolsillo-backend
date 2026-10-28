import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/models/suscripcion_model.dart';

class SuscripcionException implements Exception {
  final String message;
  final int? statusCode;

  SuscripcionException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class SuscripcionService {
  final http.Client _client;
  final String _baseUrl;

  SuscripcionService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  /// Obtiene la suscripción vigente del proveedor autenticado.
  ///
  /// Endpoint: GET /pagos/mi-suscripcion
  Future<SuscripcionModel> getMiSuscripcion() async {
    try {
      final uri = Uri.parse('$_baseUrl/pagos/mi-suscripcion');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw SuscripcionException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return SuscripcionModel.fromJson(data);
      } else if (response.statusCode == 401) {
        throw SuscripcionException('Sesión expirada.', statusCode: 401);
      } else if (response.statusCode == 404) {
        throw SuscripcionException(
          'No se encontró una suscripción registrada.',
          statusCode: 404,
        );
      } else if (response.statusCode >= 500) {
        throw SuscripcionException(
          'Error del servidor.',
          statusCode: response.statusCode,
        );
      } else {
        throw SuscripcionException(
          'Error al obtener la suscripción: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } on SuscripcionException {
      rethrow;
    } catch (e) {
      throw SuscripcionException(AppErrorMessages.networkError);
    }
  }

  void dispose() {
    _client.close();
  }
}
