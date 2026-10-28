import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/favorito_api_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class FavoritoException implements Exception {
  final String message;
  final int? statusCode;

  FavoritoException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class FavoritoService {
  final http.Client _client;
  final String _baseUrl;

  FavoritoService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  // POST /favoritos/transaccion
  Future<FavoritoApiModel> addFavoritoFromTransaccion(int transaccionId) async {
    try {
      final uri = Uri.parse('$_baseUrl/favoritos/transaccion');
      final request = FavoritoTransaccionCreateRequest(
        transaccionId: transaccionId,
      );
      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => FavoritoApiModel.fromJson(data),
        action: 'agregar negocio a favoritos',
      );
    } on FavoritoException {
      rethrow;
    } catch (e) {
      throw FavoritoException(AppErrorMessages.networkError);
    }
  }

  T _parseResponse<T>(
    http.Response response, {
    required T Function(Map<String, dynamic>) onSuccess,
    required String action,
  }) {
    if (response.statusCode == 200 || response.statusCode == 201) {
      return onSuccess(jsonDecode(response.body) as Map<String, dynamic>);
    }

    final detail = _extractDetail(response);
    switch (response.statusCode) {
      case 401:
        throw FavoritoException('Sesión expirada.', statusCode: 401);
      case 403:
        throw FavoritoException(
          'No tienes permiso para $action.',
          statusCode: 403,
        );
      case 404:
        throw FavoritoException('Transacción no encontrada.', statusCode: 404);
      case 409:
        throw FavoritoException(
          detail.isEmpty ? 'No se pudo completar la operación.' : detail,
          statusCode: 409,
        );
      default:
        if (response.statusCode >= 500) {
          throw FavoritoException(
            'Error del servidor.',
            statusCode: response.statusCode,
          );
        }
        throw FavoritoException(
          'Error al $action: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
    }
  }

  String _extractDetail(http.Response response) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return (body['detail'] ?? body['message'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  void dispose() => _client.close();
}
