import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

enum UserRole {
  clienteFinal('CLIENTE_FINAL'),
  proveedor('PROVEEDOR'),
  unknown('UNKNOWN');

  final String value;
  const UserRole(this.value);

  static UserRole fromString(String role) {
    final normalized = role.trim().toUpperCase();
    final cleaned = normalized.replaceFirst(RegExp(r'^ROLE[_\s-]*'), '');
    return UserRole.values.firstWhere(
      (r) =>
          r.value == normalized ||
          r.value == cleaned ||
          r.name.toUpperCase() == normalized ||
          r.name.toUpperCase() == cleaned,
      orElse: () => UserRole.unknown,
    );
  }
}

class AuthException implements Exception {
  final String message;
  final int? statusCode;

  AuthException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class LoginRequest {
  final String email;
  final String password;

  /// UUID estable de esta instalación (ver [SecureStorageDeviceIdProvider]).
  /// Permite al backend topar a 3 las sesiones simultáneas por cuenta.
  final String? deviceId;

  LoginRequest({required this.email, required this.password, this.deviceId});

  Map<String, dynamic> toJson() => {
    'email': email,
    'password': password,
    if (deviceId != null) 'device_id': deviceId,
  };
}

class AuthResponse {
  final String accessToken;
  final String? refreshToken;
  final String tokenType;
  final int userId;
  final UserRole userRole;
  final int? accessTokenExpiresIn;

  /// True si este login sacó a la cuenta de una suspensión voluntaria.
  final bool cuentaReactivada;

  AuthResponse({
    required this.accessToken,
    this.refreshToken,
    required this.tokenType,
    required this.userId,
    required this.userRole,
    this.accessTokenExpiresIn,
    this.cuentaReactivada = false,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    final userId = json['user_id'] as int?;
    if (userId == null) {
      // El schema del backend declara user_id como opcional, pero ningún
      // login/refresh real debería omitirlo. Fallar aquí en vez de asumir
      // userId=0 evita arrancar una sesión apuntando al "usuario 0".
      throw AuthException('Respuesta de autenticación inválida.');
    }

    final token = json['access_token'] ?? '';
    UserRole role = UserRole.unknown;

    if (token.isNotEmpty) {
      try {
        final payload = JwtDecoder.decode(token);
        final roles = payload['roles'];
        if (roles != null && roles is List && roles.isNotEmpty) {
          role = UserRole.fromString(roles[0]);
        }
      } catch (e) {
        debugPrint('Error decodificando JWT: $e');
      }
    }

    return AuthResponse(
      accessToken: token,
      refreshToken: json['refresh_token'] as String?,
      tokenType: json['token_type'] ?? 'Bearer',
      userId: userId,
      userRole: role,
      accessTokenExpiresIn: json['access_token_expires_in'] as int?,
      cuentaReactivada: json['cuenta_reactivada'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    if (refreshToken != null) 'refresh_token': refreshToken,
    'token_type': tokenType,
    'user_id': userId,
    'user_role': userRole.value,
  };

  bool get isClienteFinal => userRole == UserRole.clienteFinal;
  bool get isProveedor => userRole == UserRole.proveedor;
  bool get hasValidRole => userRole != UserRole.unknown;
}

class BackendVersionValidationResult {
  final String? backendVersion;
  final String expectedBackendVersion;
  final bool versionMatches;

  BackendVersionValidationResult({
    required this.backendVersion,
    required this.expectedBackendVersion,
    required this.versionMatches,
  });

  factory BackendVersionValidationResult.fromJson(Map<String, dynamic> json) {
    return BackendVersionValidationResult(
      backendVersion: json['backend_version']?.toString(),
      expectedBackendVersion:
          json['expected_backend_version']?.toString() ?? '',
      versionMatches: json['version_matches'] == true,
    );
  }

  bool isCompatibleWithApp(String supportedVersion) {
    return expectedBackendVersion == supportedVersion;
  }
}

class JwtDecoder {
  static Map<String, dynamic> decode(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) {
        throw Exception('Token JWT inválido');
      }

      final payload = parts[1];
      var normalized = base64.normalize(payload);
      final decoded = utf8.decode(base64.decode(normalized));
      return json.decode(decoded) as Map<String, dynamic>;
    } catch (e) {
      throw Exception('Error al decodificar JWT: $e');
    }
  }

  static bool isExpired(String token) {
    try {
      final payload = decode(token);
      if (payload['exp'] == null) return false;

      final expirationDate = DateTime.fromMillisecondsSinceEpoch(
        payload['exp'] * 1000,
      );

      return DateTime.now().isAfter(expirationDate);
    } catch (e) {
      return true;
    }
  }

  static UserRole getUserRole(String token) {
    try {
      final payload = decode(token);
      final roles = payload['roles'];

      if (roles != null && roles is List && roles.isNotEmpty) {
        return UserRole.fromString(roles[0].toString());
      }

      return UserRole.unknown;
    } catch (e) {
      return UserRole.unknown;
    }
  }
}

abstract class AuthService {
  Future<AuthResponse> login(LoginRequest request);
  Future<void> logout();
  Future<void> deleteAccount();
  Future<void> suspendAccount();
  Future<AuthResponse?> refreshAccessToken(String refreshToken);
  Future<bool> validateToken(String token);
  Future<BackendVersionValidationResult> validateBackendVersion(String token);
}

class AuthServiceImpl implements AuthService {
  final http.Client _client;
  final String _baseUrl;
  final SessionService _session = SessionService();

  AuthServiceImpl({http.Client? client, required String baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');

  @override
  Future<void> deleteAccount() async {
    final token = _session.accessToken;
    if (token == null) {
      throw AuthException('No hay sesión activa para eliminar la cuenta.');
    }
    try {
      final url = Uri.parse('$_baseUrl/profile/account');
      final response = await _client
          .delete(
            url,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 409) {
        String detail = 'No es posible eliminar la cuenta en este momento.';
        try {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          detail = data['detail'] as String? ?? detail;
        } catch (_) {}
        throw AuthException(detail, statusCode: 409);
      }

      if (response.statusCode != 204) {
        throw AuthException(
          'Error al eliminar la cuenta (${response.statusCode})',
          statusCode: response.statusCode,
        );
      }

      final userId = _session.userId;
      if (userId != null) {
        await FcmRegistrationService.defaultInstance().unregister(userId);
      }
      await _session.clearSession();
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(AppErrorMessages.networkError);
    }
  }

  @override
  Future<void> suspendAccount() async {
    final token = _session.accessToken;
    if (token == null) {
      throw AuthException('No hay sesión activa para suspender la cuenta.');
    }
    try {
      final url = Uri.parse('$_baseUrl/profile/account/suspend');
      final response = await _client
          .post(
            url,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 409) {
        String detail = 'No es posible suspender la cuenta en este momento.';
        try {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          detail = data['detail'] as String? ?? detail;
        } catch (_) {}
        throw AuthException(detail, statusCode: 409);
      }

      if (response.statusCode != 204) {
        throw AuthException(
          'Error al suspender la cuenta (${response.statusCode})',
          statusCode: response.statusCode,
        );
      }

      final userId = _session.userId;
      if (userId != null) {
        await FcmRegistrationService.defaultInstance().unregister(userId);
      }
      // Se purga del selector de cuentas guardadas igual que "Cerrar sesión":
      // el backend ya revocó los tokens, así que dejarla ahí ofrecería una
      // sesión muerta hasta el próximo login.
      await _session.clearSession();
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(AppErrorMessages.networkError);
    }
  }

  @override
  Future<AuthResponse> login(LoginRequest request) async {
    try {
      final url = Uri.parse('$_baseUrl/auth/login');

      final response = await _client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(request.toJson()),
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw AuthException(
                'Tiempo de espera agotado. Verifica tu conexión.',
              );
            },
          );

      switch (response.statusCode) {
        case 200:
        case 201:
          final data = jsonDecode(response.body);
          final auth = AuthResponse.fromJson(data);
          _session.startSession(auth);

          final versionCheck = await validateBackendVersion(auth.accessToken);
          if (!versionCheck.isCompatibleWithApp(
            ApiConfig.supportedBackendVersion,
          )) {
            await _session.clearSession();
            throw AuthException(
              'Tu version de la app ya no es compatible. Actualizala para continuar.',
              statusCode: 426,
            );
          }

          return auth;

        case 400:
          throw AuthException(
            'Datos inválidos. Verifica tu información.',
            statusCode: 400,
          );

        case 401:
          throw AuthException(
            'Credenciales incorrectas. Verifica tu email y contraseña.',
            statusCode: 401,
          );

        case 403:
          throw AuthException(
            'Acceso denegado. Tu cuenta puede estar suspendida.',
            statusCode: 403,
          );

        case 404:
          throw AuthException('Usuario no encontrado.', statusCode: 404);

        case 422:
          try {
            final data = jsonDecode(response.body);
            final message =
                data['message'] ?? data['error'] ?? 'Error de validación';
            throw AuthException(message, statusCode: 422);
          } catch (_) {
            throw AuthException('Error de validación', statusCode: 422);
          }

        case 500:
        case 502:
        case 503:
          throw AuthException(
            'Error del servidor. Intenta nuevamente más tarde.',
            statusCode: response.statusCode,
          );

        default:
          throw AuthException(
            'Error inesperado (${response.statusCode})',
            statusCode: response.statusCode,
          );
      }
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(AppErrorMessages.networkError);
    }
  }

  @override
  Future<void> logout() async {
    final userId = _session.userId;
    if (userId != null) {
      await FcmRegistrationService.defaultInstance().unregister(userId);
    }
    // Revocar refresh token en el backend (best-effort)
    final refreshToken = _session.refreshToken;
    if (refreshToken != null) {
      try {
        final url = Uri.parse('$_baseUrl/auth/logout');
        await _client
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'refresh_token': refreshToken}),
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    await _session.clearSession();
  }

  @override
  Future<AuthResponse?> refreshAccessToken(String refreshToken) async {
    try {
      final url = Uri.parse('$_baseUrl/auth/refresh');
      final response = await _client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return AuthResponse.fromJson(data);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> validateToken(String token) async {
    try {
      final url = Uri.parse('$_baseUrl/auth/validate');

      final response = await _client
          .get(
            url,
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));

      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<BackendVersionValidationResult> validateBackendVersion(
    String token,
  ) async {
    try {
      final url = Uri.parse('$_baseUrl/auth/decode-token');

      final response = await _client
          .get(
            url,
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        throw AuthException(
          'No se pudo validar version del backend.',
          statusCode: response.statusCode,
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return BackendVersionValidationResult.fromJson(data);
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(AppErrorMessages.networkError);
    }
  }

  void dispose() {
    _client.close();
  }
}

class AuthServiceFactory {
  static AuthService create({String? baseUrl}) {
    return AuthServiceImpl(baseUrl: baseUrl ?? ApiConfig.apiBaseUrl);
  }
}
