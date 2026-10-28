import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/models/store_member_model.dart';

class StoreMemberException implements Exception {
  final String message;
  final int? statusCode;

  StoreMemberException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Cuentas delegadas por sucursal (Fase 2 / HU-2a): el dueño invita a cada
/// local, gestiona la invitación pendiente o la cuenta activa, y quien
/// recibió el link se activa sin sesión (`activate`, sin AuthenticatedHttpClient).
class StoreMemberService {
  final http.Client _client;
  final String _baseUrl;

  StoreMemberService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  Future<List<Store>> getMyStores() async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/stores/',
      ).replace(queryParameters: {'page': '1', 'limit': '100'});

      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw StoreMemberException(
          _extractDetail(response) ?? 'No se pudieron cargar tus locales',
          statusCode: response.statusCode,
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final items = data['items'] as List<dynamic>;
      return items
          .map((item) => Store.fromJson(item as Map<String, dynamic>))
          .toList();
    } on StoreMemberException {
      rethrow;
    } catch (e) {
      throw StoreMemberException(AppErrorMessages.networkError);
    }
  }

  Future<StoreMemberStatus> getStatus(int localId) async {
    try {
      final uri = Uri.parse('$_baseUrl/stores/$localId/members');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw StoreMemberException(
          _extractDetail(response) ??
              'No se pudo obtener el estado de la cuenta',
          statusCode: response.statusCode,
        );
      }

      return StoreMemberStatus.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on StoreMemberException {
      rethrow;
    } catch (e) {
      throw StoreMemberException(AppErrorMessages.networkError);
    }
  }

  Future<StoreMemberInvitation> inviteMember(int localId, String email) async {
    try {
      final uri = Uri.parse('$_baseUrl/stores/$localId/members/invite');
      final response = await _client
          .post(uri, body: jsonEncode({'email': email}))
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 201) {
        throw StoreMemberException(
          _extractDetail(response) ?? 'No se pudo enviar la invitación',
          statusCode: response.statusCode,
        );
      }

      return StoreMemberInvitation.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on StoreMemberException {
      rethrow;
    } catch (e) {
      throw StoreMemberException(AppErrorMessages.networkError);
    }
  }

  Future<void> revokeMember(int localId) async {
    try {
      final uri = Uri.parse('$_baseUrl/stores/$localId/members');
      final response = await _client
          .delete(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 204) {
        throw StoreMemberException(
          _extractDetail(response) ?? 'No se pudo revocar el acceso',
          statusCode: response.statusCode,
        );
      }
    } on StoreMemberException {
      rethrow;
    } catch (e) {
      throw StoreMemberException(AppErrorMessages.networkError);
    }
  }

  Future<StoreMemberResetPasswordResult> resetMemberPassword(
    int localId,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/stores/$localId/members/reset-password');
      final response = await _client
          .post(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw StoreMemberException(
          _extractDetail(response) ?? 'No se pudo generar el código',
          statusCode: response.statusCode,
        );
      }

      return StoreMemberResetPasswordResult.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on StoreMemberException {
      rethrow;
    } catch (e) {
      throw StoreMemberException(AppErrorMessages.networkError);
    }
  }

  /// Sin sesión: quien recibió el link de invitación aún no tiene cuenta.
  static Future<void> activate({
    required String token,
    required String password,
    required bool aceptaTerminos,
    required bool aceptaUsoDatos,
    String? baseUrl,
  }) async {
    final resolvedBaseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
      RegExp(r'/+$'),
      '',
    );
    final client = http.Client();
    try {
      final uri = Uri.parse('$resolvedBaseUrl/stores/members/activate');
      final response = await client
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'token': token,
              'password': password,
              'acepta_terminos': aceptaTerminos,
              'acepta_uso_datos': aceptaUsoDatos,
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 204) {
        throw StoreMemberException(
          _extractDetail(response) ?? 'No se pudo activar la cuenta',
          statusCode: response.statusCode,
        );
      }
    } on StoreMemberException {
      rethrow;
    } catch (e) {
      throw StoreMemberException(AppErrorMessages.networkError);
    } finally {
      client.close();
    }
  }

  static String? _extractDetail(http.Response response) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'] ?? body['message'];
      return detail?.toString();
    } catch (_) {
      return null;
    }
  }

  void dispose() => _client.close();
}
