import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/calificacion_api_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class CalificacionException implements Exception {
  final String message;
  final int? statusCode;

  CalificacionException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class CalificacionService {
  final http.Client _client;
  final String _baseUrl;

  CalificacionService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  // POST /calificaciones/
  Future<CalificacionApiModel> createCalificacion(
    CalificacionCreateRequest request,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/');
      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => CalificacionApiModel.fromJson(data),
        action: 'crear calificación',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // GET /calificaciones/transaccion/{id}/status
  Future<bool> hasRatedTransaction(int transaccionId) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/calificaciones/transaccion/$transaccionId/status',
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => (data['ya_calificada'] as bool?) ?? false,
        action: 'consultar estado de calificación',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // POST /calificaciones/transaccion
  Future<CalificacionTransaccionApiResponse> createTransaccionCalificacion(
    CalificacionTransaccionCreateRequest request,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/transaccion');
      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => CalificacionTransaccionApiResponse.fromJson(data),
        action: 'crear calificación de transacción',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // GET /calificaciones/my-calificaciones
  Future<List<CalificacionApiModel>> getMyCalificaciones() async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/my-calificaciones');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      return _parseListResponse(response, action: 'obtener mis calificaciones');
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // GET /calificaciones/usuario/mi-promedio
  Future<CalificacionPromedioResponse> getMiPromedio() async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/usuario/mi-promedio');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => CalificacionPromedioResponse.fromJson(data),
        action: 'obtener promedio de calificaciones',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // GET /calificaciones/
  Future<CalificacionPaginatedResponse> getCalificaciones({
    int page = 1,
    int limit = 10,
    AspectoCalificacionEnum? aspecto,
    int? puntuacionMin,
    int? puntuacionMax,
  }) async {
    try {
      final query = <String, String>{'page': '$page', 'limit': '$limit'};

      if (aspecto != null) {
        query['aspecto_evaluado'] = aspecto.value;
      }
      if (puntuacionMin != null) {
        query['puntuacion_min'] = '$puntuacionMin';
      }
      if (puntuacionMax != null) {
        query['puntuacion_max'] = '$puntuacionMax';
      }

      final uri = Uri.parse(
        '$_baseUrl/calificaciones/',
      ).replace(queryParameters: query);

      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => CalificacionPaginatedResponse.fromJson(data),
        action: 'listar calificaciones',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // GET /calificaciones/{id}
  Future<CalificacionApiModel> getCalificacionById(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/$id');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => CalificacionApiModel.fromJson(data),
        action: 'obtener calificación',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // PUT /calificaciones/{id}
  Future<CalificacionApiModel> updateCalificacion(
    int id,
    CalificacionUpdateRequest updates,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/$id');
      final response = await _client
          .put(uri, body: jsonEncode(updates.toJson()))
          .timeout(const Duration(seconds: 30));

      return _parseResponse(
        response,
        onSuccess: (data) => CalificacionApiModel.fromJson(data),
        action: 'actualizar calificación',
      );
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
    }
  }

  // DELETE /calificaciones/{id}
  Future<void> deleteCalificacion(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/calificaciones/$id');
      final response = await _client
          .delete(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 204) {
        return;
      }

      final detail = _extractDetail(response);
      switch (response.statusCode) {
        case 401:
          throw CalificacionException('Sesión expirada.', statusCode: 401);
        case 403:
          throw CalificacionException(
            'No tienes permiso para eliminar calificación.',
            statusCode: 403,
          );
        case 404:
          throw CalificacionException(
            'Calificación no encontrada.',
            statusCode: 404,
          );
        default:
          if (response.statusCode >= 500) {
            throw CalificacionException(
              'Error del servidor.',
              statusCode: response.statusCode,
            );
          }
          throw CalificacionException(
            detail.isEmpty
                ? 'Error al eliminar calificación (HTTP ${response.statusCode})'
                : detail,
            statusCode: response.statusCode,
          );
      }
    } on CalificacionException {
      rethrow;
    } catch (e) {
      throw CalificacionException(AppErrorMessages.networkError);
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
      case 400:
        throw CalificacionException(
          detail.isEmpty ? 'Datos inválidos' : detail,
          statusCode: 400,
        );
      case 401:
        throw CalificacionException('Sesión expirada.', statusCode: 401);
      case 403:
        throw CalificacionException(
          'No tienes permiso para $action.',
          statusCode: 403,
        );
      case 404:
        throw CalificacionException(
          'Calificación no encontrada.',
          statusCode: 404,
        );
      case 409:
        throw CalificacionException(
          detail.isEmpty ? 'No se pudo completar la operación.' : detail,
          statusCode: 409,
        );
      case 422:
        throw CalificacionException(
          detail.isEmpty ? 'Error de validación de datos.' : detail,
          statusCode: 422,
        );
      default:
        if (response.statusCode >= 500) {
          throw CalificacionException(
            'Error del servidor.',
            statusCode: response.statusCode,
          );
        }
        throw CalificacionException(
          'Error al $action: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
    }
  }

  List<CalificacionApiModel> _parseListResponse(
    http.Response response, {
    required String action,
  }) {
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list
          .map(
            (item) =>
                CalificacionApiModel.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    }

    switch (response.statusCode) {
      case 401:
        throw CalificacionException('Sesión expirada.', statusCode: 401);
      case 403:
        throw CalificacionException(
          'No tienes permiso para $action.',
          statusCode: 403,
        );
      default:
        if (response.statusCode >= 500) {
          throw CalificacionException(
            'Error del servidor.',
            statusCode: response.statusCode,
          );
        }
        throw CalificacionException(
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
