import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/entrega_list_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class EntregaException implements Exception {
  final String message;
  final int? statusCode;

  EntregaException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class EntregaService {
  final http.Client _client;
  final String _baseUrl;

  EntregaService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  Future<PaginatedEntregaListResponse> getMisEntregas({
    required EntregaActor actor,
    int page = 1,
    int limit = 20,
    String? estadoEntrega,
    String? estadoTransaccion,
    bool soloActivas = false,
  }) async {
    try {
      final params = <String, String>{
        'actor': actor.value,
        'page': '$page',
        'limit': '$limit',
        if (estadoEntrega != null) 'estado_entrega': estadoEntrega,
        if (estadoTransaccion != null) 'estado_transaccion': estadoTransaccion,
        'solo_activas': '$soloActivas',
      };
      final uri = Uri.parse(
        '$_baseUrl/entregas/mias',
      ).replace(queryParameters: params);
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw EntregaException('Tiempo de espera agotado.'),
          );

      if (response.statusCode == 200) {
        return PaginatedEntregaListResponse.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }

      final detail = _extractDetail(response);
      switch (response.statusCode) {
        case 401:
          throw EntregaException('Sesión expirada.', statusCode: 401);
        case 403:
          throw EntregaException(
            detail.isEmpty
                ? 'No tienes permiso para consultar entregas.'
                : detail,
            statusCode: 403,
          );
        case 404:
          throw EntregaException(
            detail.isEmpty ? 'Recurso no encontrado.' : detail,
            statusCode: 404,
          );
        default:
          if (response.statusCode >= 500) {
            throw EntregaException(
              'Error del servidor.',
              statusCode: response.statusCode,
            );
          }
          throw EntregaException(
            detail.isEmpty
                ? 'Error al consultar entregas: HTTP ${response.statusCode}'
                : detail,
            statusCode: response.statusCode,
          );
      }
    } on EntregaException {
      rethrow;
    } catch (e) {
      throw EntregaException(AppErrorMessages.networkError);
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
