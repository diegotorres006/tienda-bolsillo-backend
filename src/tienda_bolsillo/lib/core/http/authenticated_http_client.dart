import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/screens/login_screen.dart';

class AuthenticatedHttpClient extends http.BaseClient {
  final http.Client _inner;
  final SessionService _session = SessionService();

  AuthenticatedHttpClient(this._inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    debugPrint('[Network] 📡 Enviando: ${request.method} ${request.url}');

    // 1. Refresco proactivo: si el access token vence pronto y hay refresh token.
    if (_session.isAccessTokenExpiringSoon() && _session.refreshToken != null) {
      debugPrint('[Network] 🔄 Refrescando token proactivamente...');
      await _session.performRefresh();
    }

    if (request is http.MultipartRequest) {
      return _sendMultipart(request);
    }

    _injectHeaders(request);

    try {
      final response = await _inner.send(request);
      debugPrint(
        '[Network] ✅ Respuesta: ${response.statusCode} de ${request.url}',
      );

      // 2. Refresco reactivo: 401 inesperado (token expirado sin actividad previa).
      if (response.statusCode == 401 && _session.refreshToken != null) {
        debugPrint(
          '[Network] 🔐 401 Detectado, intentando refresco reactivo...',
        );
        final wasAuthenticated = _session.isAuthenticated;
        final refreshed = await _session.performRefresh();

        if (!refreshed) {
          debugPrint('[Network] ❌ Refresco fallido, redirigiendo a login');
          await _session.clearSession();
          if (wasAuthenticated) _redirectToLogin();
          return response;
        }

        debugPrint('[Network] ♻️ Reintentando petición tras refresco exitoso');
        if (request is http.Request) {
          final retry = http.Request(request.method, request.url)
            ..headers.addAll(request.headers)
            ..body = request.body;
          _injectHeaders(retry);
          return await _inner.send(retry);
        }
      }
      return response;
    } catch (e) {
      debugPrint('[Network] 🆘 Error fatal en conexión: $e');
      rethrow;
    }
  }

  /// Envía un MultipartRequest reintentándolo tras un refresh de token si
  /// hace falta. Los MultipartFile solo se pueden leer una vez, así que sus
  /// bytes se materializan primero para poder reconstruir una petición
  /// nueva (mismos campos, mismos archivos) tanto para el intento inicial
  /// como para el reintento.
  Future<http.StreamedResponse> _sendMultipart(
    http.MultipartRequest original,
  ) async {
    final files = <_MultipartFileData>[];
    for (final file in original.files) {
      files.add(
        _MultipartFileData(
          field: file.field,
          bytes: await file.finalize().toBytes(),
          filename: file.filename,
          contentType: file.contentType,
        ),
      );
    }

    http.MultipartRequest buildRequest() {
      final req = http.MultipartRequest(original.method, original.url)
        ..headers.addAll(original.headers)
        ..fields.addAll(original.fields);
      for (final file in files) {
        req.files.add(
          http.MultipartFile.fromBytes(
            file.field,
            file.bytes,
            filename: file.filename,
            contentType: file.contentType,
          ),
        );
      }
      return req;
    }

    final firstAttempt = buildRequest();
    _injectHeaders(firstAttempt);
    final response = await _inner.send(firstAttempt);
    debugPrint(
      '[Network] ✅ Respuesta: ${response.statusCode} de ${original.url}',
    );

    if (response.statusCode == 401 && _session.refreshToken != null) {
      debugPrint('[Network] 🔐 401 Detectado, intentando refresco reactivo...');
      final wasAuthenticated = _session.isAuthenticated;
      final refreshed = await _session.performRefresh();

      if (!refreshed) {
        debugPrint('[Network] ❌ Refresco fallido, redirigiendo a login');
        await _session.clearSession();
        if (wasAuthenticated) _redirectToLogin();
        return response;
      }

      debugPrint('[Network] ♻️ Reintentando petición tras refresco exitoso');
      final retry = buildRequest();
      _injectHeaders(retry);
      return await _inner.send(retry);
    }

    return response;
  }

  void _injectHeaders(http.BaseRequest request) {
    final token = _session.accessToken;
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.headers['Accept'] = 'application/json';

    if (request is http.Request && request.bodyBytes.isNotEmpty) {
      final existingKey = request.headers.keys.firstWhere(
        (k) => k.toLowerCase() == 'content-type',
        orElse: () => '',
      );
      if (existingKey.isNotEmpty) request.headers.remove(existingKey);
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
    }
  }

  void _redirectToLogin() {
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }
}

class _MultipartFileData {
  final String field;
  final List<int> bytes;
  final String? filename;
  final MediaType? contentType;

  _MultipartFileData({
    required this.field,
    required this.bytes,
    required this.filename,
    required this.contentType,
  });
}
