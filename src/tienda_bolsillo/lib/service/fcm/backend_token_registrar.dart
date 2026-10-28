import 'package:http/http.dart' as http;

import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/config/flutter_plataform.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';

import 'i_fcm_token_registrar.dart';

/// Implementación de [IFcmTokenRegistrar] que persiste el token en el backend.
///
/// Responsabilidad única: hacer las llamadas HTTP a /fcm/token.
/// No sabe nada de Firebase ni de la persistencia local.
class BackendTokenRegistrar implements IFcmTokenRegistrar {
  final http.Client _client;
  final String _baseUrl;

  BackendTokenRegistrar({http.Client? client})
    : _client = client ?? AuthenticatedHttpClient(http.Client()),
      _baseUrl = '${ApiConfig.apiBaseUrl}/fcm';

  @override
  Future<void> registerToken(String token, String deviceId) async {
    final uri = Uri.parse('$_baseUrl/token').replace(
      queryParameters: {
        'fcm_token': token,
        'current_platform': getPlatform(),
        'device_id': deviceId,
      },
    );
    final response = await _client.post(uri);
    if (response.statusCode != 200) {
      throw Exception(
        'FCM register falló: ${response.statusCode} — ${response.body}',
      );
    }
  }

  @override
  Future<void> unregisterToken(String token, String deviceId) async {
    final uri = Uri.parse(
      '$_baseUrl/token',
    ).replace(queryParameters: {'fcm_token': token, 'device_id': deviceId});
    await _client.delete(uri);
  }

  @override
  Future<void> deactivateCurrentAccount(String deviceId) async {
    final uri = Uri.parse(
      '$_baseUrl/cuenta-dispositivo/desactivar',
    ).replace(queryParameters: {'device_id': deviceId});
    final response = await _client.patch(uri);
    if (response.statusCode != 200) {
      throw Exception(
        'FCM deactivateCurrentAccount falló: ${response.statusCode} — ${response.body}',
      );
    }
  }
}
