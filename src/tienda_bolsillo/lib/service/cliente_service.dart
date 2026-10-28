import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/cliente_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class ClienteException implements Exception {
  final String message;
  final int? statusCode;

  ClienteException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ClienteService {
  final http.Client _client;
  final String _baseUrl;

  ClienteService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  /// Obtiene los datos públicos de un cliente por su ID
  ///
  /// Endpoint: GET /api/customers/{id}
  Future<ClientePublicResponse> getCustomerById(int customerId) async {
    try {
      final uri = Uri.parse('$_baseUrl/customers/$customerId');

      debugPrint('[ClienteService] GET $uri');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw ClienteException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );

      debugPrint('[ClienteService] Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return ClientePublicResponse.fromJson(data);
      } else if (response.statusCode == 401) {
        throw ClienteException(
          'Sesion expirada. Inicia sesion nuevamente.',
          statusCode: 401,
        );
      } else if (response.statusCode == 403) {
        throw ClienteException(
          'No tienes permiso para ver este cliente.',
          statusCode: 403,
        );
      } else if (response.statusCode == 404) {
        throw ClienteException('Cliente no encontrado.', statusCode: 404);
      } else if (response.statusCode >= 500) {
        throw ClienteException(
          'Error del servidor. Intenta mas tarde.',
          statusCode: response.statusCode,
        );
      } else {
        throw ClienteException(
          'Error al obtener cliente: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } on ClienteException {
      rethrow;
    } catch (e) {
      debugPrint('[ClienteService] Error: $e');
      throw ClienteException(AppErrorMessages.networkError);
    }
  }

  /// Obtiene el perfil del cliente autenticado.
  ///
  /// Endpoint: GET /api/customers/
  Future<ClientePublicResponse> getAuthenticatedCustomer() async {
    try {
      final uri = Uri.parse('$_baseUrl/customers/');

      debugPrint('[ClienteService] GET $uri');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw ClienteException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );

      debugPrint('[ClienteService] Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return ClientePublicResponse.fromJson(data);
      } else if (response.statusCode == 401) {
        throw ClienteException(
          'Sesion expirada. Inicia sesion nuevamente.',
          statusCode: 401,
        );
      } else if (response.statusCode == 403) {
        throw ClienteException(
          'No tienes permisos de cliente.',
          statusCode: 403,
        );
      } else if (response.statusCode == 404) {
        throw ClienteException('Cliente no encontrado.', statusCode: 404);
      } else if (response.statusCode >= 500) {
        throw ClienteException(
          'Error del servidor. Intenta mas tarde.',
          statusCode: response.statusCode,
        );
      } else {
        throw ClienteException(
          'Error al obtener perfil: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } on ClienteException {
      rethrow;
    } catch (e) {
      debugPrint('[ClienteService] Error: $e');
      throw ClienteException(AppErrorMessages.networkError);
    }
  }

  /// Crea una imagen de perfil (cliente sin foto previa).
  ///
  /// Endpoint: POST /api/profile/client/image
  Future<String> createProfileImage(String base64) async {
    try {
      final uri = Uri.parse('$_baseUrl/profile/client/image');
      final response = await _client
          .post(uri, body: jsonEncode({'contenido_base64': base64}))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['id'] as String;
      }
      throw ClienteException(
        'Error al subir imagen: HTTP ${response.statusCode}',
      );
    } on ClienteException {
      rethrow;
    } catch (e) {
      throw ClienteException(AppErrorMessages.networkError);
    }
  }

  /// Actualiza la imagen de perfil existente.
  ///
  /// Endpoint: PUT /api/profile/client/image
  Future<String> updateProfileImage(String base64) async {
    try {
      final uri = Uri.parse('$_baseUrl/profile/client/image');
      final response = await _client
          .put(uri, body: jsonEncode({'contenido_base64': base64}))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['id'] as String;
      }
      throw ClienteException(
        'Error al actualizar imagen: HTTP ${response.statusCode}',
      );
    } on ClienteException {
      rethrow;
    } catch (e) {
      throw ClienteException(AppErrorMessages.networkError);
    }
  }

  /// Foto de perfil de un usuario, en binario.
  ///
  /// Endpoint: GET /api/images/{image_id}
  Future<Uint8List?> getImageBytes(String imageId) async {
    try {
      return await fetchImageBytes(
        _client,
        Uri.parse('$_baseUrl/images/$imageId'),
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _client.close();
  }
}
