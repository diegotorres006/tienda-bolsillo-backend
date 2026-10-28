import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/document_attachment.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class CuentaException implements Exception {
  final String message;
  final int? statusCode;
  CuentaException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Servicio para gestionar cuentas bancarias.
///
/// Endpoints cubiertos:
/// - GET /api/cuentas/{id}                  → obtener cuenta por ID
/// - GET /api/cuentas/usuario/{usuario_id}  → listar cuentas de un usuario
class CuentaService {
  Future<void> editarCuenta(CuentaInfo cuenta) async {
    final data = {
      'banco_id': cuenta.bancoId,
      'numero_cuenta': cuenta.numeroCuenta,
      'tipo_cuenta': cuenta.tipoCuenta,
      'nombre_titular': cuenta.nombreTitular,
      'ci_ruc': cuenta.ciRuc,
      'email': cuenta.email,
    };
    final uri = Uri.parse('$_baseUrl/cuentas/${cuenta.id}');
    final response = await _client.patch(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(data),
    );
    if (response.statusCode != 200) {
      throw CuentaException(AppErrorMessages.serverUnavailable);
    }
  }

  final http.Client _client;
  final String _baseUrl;

  CuentaService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  // ─── GET /api/cuentas/{id} ───────────────────────────────────────
  Future<CuentaInfo> getCuentaById(int cuentaId) async {
    try {
      final uri = Uri.parse('$_baseUrl/cuentas/$cuentaId');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
          );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return CuentaInfo.fromJson(data);
      }
      final detail = _extractDetail(response);
      switch (response.statusCode) {
        case 401:
          throw CuentaException('Sesión expirada.', statusCode: 401);
        case 404:
          throw CuentaException('Cuenta no encontrada.', statusCode: 404);
        default:
          throw CuentaException(
            detail.isEmpty ? 'Error al obtener cuenta' : detail,
            statusCode: response.statusCode,
          );
      }
    } on CuentaException {
      rethrow;
    } catch (e) {
      throw CuentaException(AppErrorMessages.networkError);
    }
  }

  // ─── GET /api/cuentas/usuario/{usuario_id} ───────────────────────
  Future<List<CuentaInfo>> getCuentasByUsuario(
    int usuarioId, {
    bool incluirPendientes = false,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/cuentas/usuario/$usuarioId?incluir_pendientes=$incluirPendientes',
      );
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
          );
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list
            .map((item) => CuentaInfo.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      final detail = _extractDetail(response);
      throw CuentaException(
        detail.isEmpty ? 'Error al listar cuentas' : detail,
        statusCode: response.statusCode,
      );
    } on CuentaException {
      rethrow;
    } catch (e) {
      throw CuentaException(AppErrorMessages.networkError);
    }
  }

  // ─── POST /api/cuentas/ ────────────────────────────────────────
  Future<void> createCuenta(Map<String, dynamic> data) async {
    final uri = Uri.parse('$_baseUrl/cuentas/');
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(data),
        )
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
        );
    if (response.statusCode != 201) {
      final detail = _extractDetail(response);
      throw CuentaException(
        detail.isEmpty ? 'Error al registrar cuenta' : detail,
        statusCode: response.statusCode,
      );
    }
  }

  // ─── POST /api/cuentas/verificacion (proveedor, requiere documento) ─────
  /// Solo para proveedores que ya completaron Nivel 1. A diferencia de
  /// [createCuenta], la cuenta queda PENDIENTE_VERIFICACION hasta que un
  /// admin revise el documento de respaldo -- no puede usarse para cobrar/
  /// retirar de inmediato. Ver api/v1/cuentas.py::create_cuenta_verificacion.
  Future<void> createCuentaVerificacion(
    Map<String, dynamic> data,
    List<DocumentAttachment> documentoCertBancario,
  ) async {
    final uri = Uri.parse('$_baseUrl/cuentas/verificacion');
    final request = http.MultipartRequest('POST', uri);
    request.fields['payload'] = jsonEncode(data);
    for (final doc in documentoCertBancario) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'documento_cert_bancario',
          doc.bytes,
          filename: doc.filename,
          contentType: MediaType.parse(doc.mimeType),
        ),
      );
    }
    final streamed = await _client
        .send(request)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
        );
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 201) {
      final detail = _extractDetail(response);
      throw CuentaException(
        detail.isEmpty ? 'Error al registrar cuenta' : detail,
        statusCode: response.statusCode,
      );
    }
  }

  // ─── PATCH /api/cuentas/{cuenta_id} ─────────────────────────────
  Future<void> updateCuenta(int cuentaId, Map<String, dynamic> data) async {
    final uri = Uri.parse('$_baseUrl/cuentas/$cuentaId');
    debugPrint('[PATCH] URL: ${uri.toString()}');
    debugPrint('[PATCH] Body: ${jsonEncode(data)}');
    final response = await _client
        .patch(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(data),
        )
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
        );
    debugPrint('[PATCH] Status: ${response.statusCode}');
    debugPrint('[PATCH] Response: ${response.body}');
    if (response.statusCode != 200) {
      final detail = _extractDetail(response);
      throw CuentaException(
        detail.isEmpty ? 'Error al editar cuenta' : detail,
        statusCode: response.statusCode,
      );
    }
  }

  Future<List<CuentaInfo>> getCuentasByProveedor(int proveedorId) async {
    try {
      final uri = Uri.parse('$_baseUrl/cuentas/proveedor/$proveedorId');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
          );
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list
            .map((item) => CuentaInfo.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      final detail = _extractDetail(response);
      throw CuentaException(
        detail.isEmpty ? 'Error al listar cuentas del negocio' : detail,
        statusCode: response.statusCode,
      );
    } on CuentaException {
      rethrow;
    } catch (e) {
      throw CuentaException(AppErrorMessages.networkError);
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

  // ─── DELETE /api/cuentas/{cuenta_id} ─────────────────────────────
  Future<void> deleteCuenta(int cuentaId) async {
    final uri = Uri.parse('$_baseUrl/cuentas/$cuentaId');
    final response = await _client
        .delete(uri)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw CuentaException('Tiempo de espera agotado.'),
        );
    if (response.statusCode != 204) {
      final detail = _extractDetail(response);
      throw CuentaException(
        detail.isEmpty ? 'Error al eliminar cuenta' : detail,
        statusCode: response.statusCode,
      );
    }
  }
}
