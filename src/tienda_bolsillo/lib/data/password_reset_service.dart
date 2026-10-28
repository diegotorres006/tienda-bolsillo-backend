import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';

class PasswordResetService {
  PasswordResetService({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  final http.Client _client;
  final String _baseUrl;

  Future<bool> isEmailRegistered(String email) async {
    final uri = Uri.parse(
      '$_baseUrl/auth/check-email',
    ).replace(queryParameters: {'email': email.trim()});
    final response = await _client.get(uri);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      try {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return body['available'] == false;
      } catch (_) {
        throw Exception('Error al validar el correo');
      }
    }

    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final message =
          body['message'] ?? body['detail'] ?? 'Error al validar el correo';
      throw Exception(message);
    } catch (_) {
      throw Exception(
        'Error al validar el correo: HTTP ${response.statusCode}',
      );
    }
  }

  Future<void> requestReset({required String email}) async {
    final uri = Uri.parse('$_baseUrl/auth/forgot-password');
    final response = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim()}),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }

    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final message =
          body['message'] ?? body['detail'] ?? 'Error al solicitar código';
      throw Exception(message);
    } catch (_) {
      throw Exception('Error al solicitar código: HTTP ${response.statusCode}');
    }
  }

  Future<void> resetPassword({
    required String code,
    required String newPassword,
  }) async {
    final uri = Uri.parse('$_baseUrl/auth/reset-password');
    final response = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'code': code.trim(), 'new_password': newPassword}),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }

    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final message =
          body['message'] ??
          body['detail'] ??
          'Error al restablecer contraseña';
      throw Exception(message);
    } catch (_) {
      throw Exception(
        'Error al restablecer contraseña: HTTP ${response.statusCode}',
      );
    }
  }

  Future<void> verifyResetCode({
    required String email,
    required String code,
  }) async {
    final uri = Uri.parse('$_baseUrl/auth/verify-reset-code');
    final response = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim(), 'code': code.trim()}),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }

    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final message =
          body['message'] ??
          body['detail'] ??
          'Código de verificación inválido';
      throw Exception(message);
    } catch (_) {
      throw Exception('Error al verificar código: HTTP ${response.statusCode}');
    }
  }
}
