import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/models/document_attachment.dart';

class SignupException implements Exception {
  final String message;
  final int? statusCode;

  SignupException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class RegistrationAvailability {
  final bool emailAvailable;
  final bool rucAvailable;
  final bool cedulaAvailable;
  final bool numeroIdentificacionAvailable;
  final bool numeroCuentaAvailable;

  const RegistrationAvailability({
    required this.emailAvailable,
    required this.rucAvailable,
    required this.cedulaAvailable,
    required this.numeroIdentificacionAvailable,
    required this.numeroCuentaAvailable,
  });
}

class SignupService {
  final http.Client _client;
  final String _baseUrl;

  SignupService({String? baseUrl})
    : _client = http.Client(),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  static const _headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  /// Verifica el email con código. POST /auth/verify-email
  Future<void> verifyEmail(String email, String code) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/auth/verify-email'),
          headers: _headers,
          body: jsonEncode({'email': email, 'code': code}),
        )
        .timeout(const Duration(seconds: 30));
    _handleResponse(response);
  }

  /// Solicita verificación de email. POST /auth/request-verification
  Future<int?> requestVerification(
    Map<String, dynamic> userData, {
    bool resend = false,
  }) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/auth/request-verification?resend=$resend'),
          headers: _headers,
          body: jsonEncode({'user_data': userData}),
        )
        .timeout(const Duration(seconds: 30));
    _handleResponse(response);

    if (response.body.isEmpty) return null;
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final expires = body['expires_in_minutes'];
      if (expires is num) return expires.toInt();
    } catch (_) {
      // noop: fallback handled by caller
    }
    return null;
  }

  /// Reenvía el código de verificación. POST /auth/resend-verification
  Future<int?> resendVerificationCode(String email) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/auth/resend-verification'),
          headers: _headers,
          body: jsonEncode({'email': email}),
        )
        .timeout(const Duration(seconds: 30));
    _handleResponse(response);

    if (response.body.isEmpty) return null;
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final expires = body['expires_in_minutes'];
      if (expires is num) return expires.toInt();
    } catch (_) {}
    return null;
  }

  /// Consulta si un email ya existe. GET /auth/check-email
  Future<bool> isEmailAvailable(String email) async {
    final uri = Uri.parse(
      '$_baseUrl/auth/check-email',
    ).replace(queryParameters: {'email': email.trim()});

    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['available'] == true;
    }

    _handleResponse(response);
    return false;
  }

  /// Consulta disponibilidad de datos de registro. GET /auth/check-registration-availability
  Future<RegistrationAvailability> checkRegistrationAvailability({
    String? email,
    String? ruc,
    String? cedula,
    String? numeroIdentificacion,
    String? numeroCuenta,
  }) async {
    final queryParams = <String, String>{};
    if (email != null && email.trim().isNotEmpty) {
      queryParams['email'] = email.trim();
    }
    if (ruc != null && ruc.trim().isNotEmpty) {
      queryParams['ruc'] = ruc.trim();
    }
    if (cedula != null && cedula.trim().isNotEmpty) {
      queryParams['cedula'] = cedula.trim();
    }
    if (numeroIdentificacion != null &&
        numeroIdentificacion.trim().isNotEmpty) {
      queryParams['numero_identificacion'] = numeroIdentificacion.trim();
    }
    if (numeroCuenta != null && numeroCuenta.trim().isNotEmpty) {
      queryParams['numero_cuenta'] = numeroCuenta.trim();
    }

    final uri = Uri.parse(
      '$_baseUrl/auth/check-registration-availability',
    ).replace(queryParameters: queryParams);

    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return RegistrationAvailability(
        emailAvailable: body['email_available'] == true,
        rucAvailable: body['ruc_available'] == true,
        cedulaAvailable: body['cedula_available'] == true,
        numeroIdentificacionAvailable:
            body['numero_identificacion_available'] == true,
        numeroCuentaAvailable: body['numero_cuenta_available'] == true,
      );
    }

    _handleResponse(response);
    return const RegistrationAvailability(
      emailAvailable: true,
      rucAvailable: true,
      cedulaAvailable: true,
      numeroIdentificacionAvailable: true,
      numeroCuentaAvailable: true,
    );
  }

  /// Verifica si una cédula existe como cliente (para permitir que proveedores usen la misma cédula)
  Future<bool> isCedulaRegisteredAsClient(String cedula) async {
    if (cedula.trim().isEmpty) return false;

    final uri = Uri.parse(
      '$_baseUrl/auth/check-cedula-as-client',
    ).replace(queryParameters: {'cedula': cedula.trim()});

    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return body['cedula_exists_as_client'] == true;
      }

      // Si el endpoint no existe, asumir que no está disponible
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Verifica código y REGISTRA cliente completamente. POST /auth/verify-and-register
  /// Para Natural/Extranjero: [docsIdentificacion] contiene la cédula o pasaporte.
  /// Para Jurídica: [docsRuc], [docsCedulaRepresentante] y [docsCert] son obligatorios.
  Future<void> verifyAndRegisterCustomer({
    required String email,
    required String code,
    required Map<String, dynamic> payload,
    required List<DocumentAttachment> docsIdentificacion,
    List<DocumentAttachment>? docsRuc,
    List<DocumentAttachment>? docsCedulaRepresentante,
    List<DocumentAttachment>? docsCert,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$_baseUrl/auth/verify-and-register'),
    );
    request.headers['Accept'] = 'application/json';
    request.fields['email'] = email;
    request.fields['code'] = code;
    request.fields['signup_payload'] = jsonEncode(payload);
    for (final doc in docsIdentificacion) {
      request.files.add(_documentPart('documento_identificacion', doc));
    }
    if (docsRuc != null) {
      for (final doc in docsRuc) {
        request.files.add(_documentPart('documento_ruc', doc));
      }
    }
    if (docsCedulaRepresentante != null) {
      for (final doc in docsCedulaRepresentante) {
        request.files.add(_documentPart('documento_cedula_representante', doc));
      }
    }
    if (docsCert != null) {
      for (final doc in docsCert) {
        request.files.add(_documentPart('documento_cert_bancario', doc));
      }
    }
    final streamed = await request.send().timeout(const Duration(seconds: 120));
    final response = await http.Response.fromStream(streamed);
    _handleResponse(response);
  }

  http.MultipartFile _documentPart(String fieldName, DocumentAttachment doc) {
    return http.MultipartFile.fromBytes(
      fieldName,
      doc.bytes,
      filename: doc.filename,
      contentType: MediaType.parse(doc.mimeType),
    );
  }

  void _handleResponse(http.Response response) {
    if (response.statusCode == 200 || response.statusCode == 201) return;

    String message;
    try {
      final body = jsonDecode(response.body);
      // FastAPI validation errors vienen en body['detail']
      final detail = body['detail'];
      if (detail is List) {
        message = detail
            .map((e) => '${e['loc']?.last ?? ''}: ${e['msg'] ?? ''}')
            .join(', ');
      } else {
        message = detail?.toString() ?? 'Error desconocido';
      }
    } catch (_) {
      message = 'Error del servidor (${response.statusCode})';
    }

    switch (response.statusCode) {
      case 400:
        throw SignupException(message, statusCode: 400);
      case 409:
        // Usar el mensaje específico del backend (RUC, Email, Cédula duplicado)
        throw SignupException(
          message.isNotEmpty
              ? message
              : 'El email, RUC o cédula ya está registrado.',
          statusCode: 409,
        );
      case 422:
        throw SignupException(message, statusCode: 422);
      case 500:
      case 502:
      case 503:
        throw SignupException(
          'Error del servidor. Por favor intenta de nuevo en unos momentos.',
          statusCode: response.statusCode,
        );
      default:
        throw SignupException(message, statusCode: response.statusCode);
    }
  }

  void dispose() => _client.close();
}
