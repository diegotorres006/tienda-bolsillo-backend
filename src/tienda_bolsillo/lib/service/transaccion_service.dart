import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class TransaccionException implements Exception {
  final String message;
  final int? statusCode;
  TransaccionException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Servicio para gestionar transacciones de pago por transferencia
/// bancaria: crear, actualizar, validar/anular, entrega e imagen.
class TransaccionService {
  final http.Client _client;
  final String _baseUrl;

  TransaccionService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  // ─── POST /api/transacciones/ ───────────────────────────────────
  Future<TransaccionResponse> createTransaccion(
    TransaccionCreateRequest request,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/transacciones/');
      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'registrar pago',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── PUT /api/transacciones/{id} ─────────────────────────────────
  Future<TransaccionResponse> updateTransaccion(
    int transaccionId,
    TransaccionUpdateRequest updates,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/transacciones/$transaccionId');
      final response = await _client
          .put(uri, body: jsonEncode(updates.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'actualizar transacción',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── GET /api/transacciones/{id} ─────────────────────────────────
  Future<TransaccionResponse> getTransaccionById(int transaccionId) async {
    try {
      final uri = Uri.parse('$_baseUrl/transacciones/$transaccionId');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'obtener transacción',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── GET /api/transacciones/orden/{orden_id} ─────────────────────
  Future<TransaccionResponse> getTransaccionByOrden(int ordenId) async {
    try {
      final uri = Uri.parse('$_baseUrl/transacciones/orden/$ordenId');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'obtener transacción de la orden',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── PATCH /api/transacciones/{id}/validar ───────────────────────
  Future<TransaccionResponse> validarTransaccion(int transaccionId) async {
    try {
      final uri = Uri.parse('$_baseUrl/transacciones/$transaccionId/validar');
      final response = await _client
          .patch(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'validar transacción',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── PATCH /api/transacciones/{id}/anular ────────────────────────
  /// El motivo es obligatorio: el cliente necesita saber qué corregir antes
  /// de volver a subir un comprobante.
  Future<TransaccionResponse> anularTransaccion(
    int transaccionId, {
    required String motivo,
    String? nota,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/transacciones/$transaccionId/anular');
      final response = await _client
          .patch(
            uri,
            body: jsonEncode({
              'motivo': motivo,
              if (nota != null) 'nota': nota,
            }),
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'anular transacción',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── PATCH /api/transacciones/{id}/entrega/estado ─────────────────
  Future<TransaccionResponse> actualizarEntregaEstado(
    int transaccionId,
    EntregaEstadoUpdateRequest request,
  ) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/transacciones/$transaccionId/entrega/estado',
      );
      final response = await _client
          .patch(uri, body: jsonEncode(request.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'actualizar entrega',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── PATCH /api/transacciones/{id}/entrega/confirmar ──────────────
  Future<TransaccionResponse> confirmarEntrega(
    int transaccionId, {
    String? codigoConfirmacion,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/transacciones/$transaccionId/entrega/confirmar',
      );
      final response = await _client
          .patch(
            uri,
            body: jsonEncode(
              EntregaConfirmRequest(
                codigoConfirmacion: codigoConfirmacion,
              ).toJson(),
            ),
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: 'confirmar entrega',
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── PATCH /api/transacciones/{id}/entrega/registrar ──────────────
  /// El proveedor cierra la entrega con el código del cliente. Sin código,
  /// queda registrada como declaración y no se cierra sola.
  Future<TransaccionResponse> registrarEntrega(
    int transaccionId, {
    String? codigoConfirmacion,
    String? observaciones,
  }) async {
    return _accionEntrega(
      transaccionId,
      ruta: 'registrar',
      metodo: 'PATCH',
      body: {
        if (codigoConfirmacion != null)
          'codigo_confirmacion': codigoConfirmacion,
        if (observaciones != null) 'observaciones': observaciones,
      },
      action: 'registrar la entrega',
    );
  }

  // ─── POST /api/transacciones/{id}/entrega/disputa ─────────────────
  /// El cliente reporta un problema con una entrega ya registrada.
  Future<TransaccionResponse> abrirDisputa(
    int transaccionId, {
    required String motivo,
  }) async {
    return _accionEntrega(
      transaccionId,
      ruta: 'disputa',
      metodo: 'POST',
      body: {'motivo': motivo},
      action: 'reportar el problema',
    );
  }

  // ─── POST /api/transacciones/{id}/entrega/disputa/retirar ─────────
  /// El cliente da por resuelto su propio reclamo.
  Future<TransaccionResponse> retirarDisputa(int transaccionId) async {
    return _accionEntrega(
      transaccionId,
      ruta: 'disputa/retirar',
      metodo: 'POST',
      body: const {},
      action: 'retirar el reclamo',
    );
  }

  Future<TransaccionResponse> _accionEntrega(
    int transaccionId, {
    required String ruta,
    required String metodo,
    required Map<String, dynamic> body,
    required String action,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/transacciones/$transaccionId/entrega/$ruta',
      );
      final encoded = jsonEncode(body);
      final response =
          await (metodo == 'POST'
                  ? _client.post(uri, body: encoded)
                  : _client.patch(uri, body: encoded))
              .timeout(
                const Duration(seconds: 30),
                onTimeout: () =>
                    throw TransaccionException('Tiempo de espera agotado.'),
              );
      return _parseResponse(
        response,
        onSuccess: (data) => TransaccionResponse.fromJson(data),
        action: action,
      );
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── GET /api/transacciones/cliente/{cliente_id} (paginado) ──────
  Future<PaginatedTransaccionResponse> getTransaccionesByCliente(
    int clienteId, {
    int page = 1,
    int limit = 10,
    EstadoTransaccion? estado,
    DateTime? fechaDesde,
    DateTime? fechaHasta,
  }) async {
    try {
      final params = <String, String>{
        'page': '$page',
        'limit': '$limit',
        if (estado != null) 'estado': estado.value,
        if (fechaDesde != null)
          'fecha_desde':
              '${fechaDesde.year}-${fechaDesde.month.toString().padLeft(2, '0')}-${fechaDesde.day.toString().padLeft(2, '0')}',
        if (fechaHasta != null)
          'fecha_hasta':
              '${fechaHasta.year}-${fechaHasta.month.toString().padLeft(2, '0')}-${fechaHasta.day.toString().padLeft(2, '0')}',
      };
      final uri = Uri.parse(
        '$_baseUrl/transacciones/cliente/$clienteId',
      ).replace(queryParameters: params);
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parsePaginatedResponse(response, action: 'listar transacciones');
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── GET /api/transacciones/proveedor/mis-pagos (paginado) ───────
  Future<PaginatedTransaccionResponse> getTransaccionesByProveedor({
    int page = 1,
    int limit = 10,
    EstadoTransaccion? estado,
    DateTime? fechaDesde,
    DateTime? fechaHasta,
  }) async {
    try {
      final params = <String, String>{
        'page': '$page',
        'limit': '$limit',
        if (estado != null) 'estado': estado.value,
        if (fechaDesde != null)
          'fecha_desde':
              '${fechaDesde.year}-${fechaDesde.month.toString().padLeft(2, '0')}-${fechaDesde.day.toString().padLeft(2, '0')}',
        if (fechaHasta != null)
          'fecha_hasta':
              '${fechaHasta.year}-${fechaHasta.month.toString().padLeft(2, '0')}-${fechaHasta.day.toString().padLeft(2, '0')}',
      };
      final uri = Uri.parse(
        '$_baseUrl/transacciones/proveedor/mis-pagos',
      ).replace(queryParameters: params);
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () =>
                throw TransaccionException('Tiempo de espera agotado.'),
          );
      return _parsePaginatedResponse(response, action: 'listar pagos negocio');
    } on TransaccionException {
      rethrow;
    } catch (e) {
      throw TransaccionException(AppErrorMessages.networkError);
    }
  }

  // ─── GET /api/transacciones/{id}/imagen ──────────────────────────
  Future<Uint8List?> getTransaccionImagenBytes(int transaccionId) async {
    try {
      return await fetchImageBytes(
        _client,
        Uri.parse('$_baseUrl/transacciones/$transaccionId/imagen'),
      );
    } catch (_) {
      return null;
    }
  }

  // ─── Helpers ─────────────────────────────────────────────────────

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
        throw TransaccionException(
          detail.isEmpty ? 'Datos inválidos' : detail,
          statusCode: 400,
        );
      case 401:
        throw TransaccionException('Sesión expirada.', statusCode: 401);
      case 403:
        throw TransaccionException(
          'No tienes permiso para $action.',
          statusCode: 403,
        );
      case 404:
        throw TransaccionException(
          'Transacción no encontrada.',
          statusCode: 404,
        );
      case 409:
        throw TransaccionException(
          detail.isEmpty ? 'Conflicto al procesar la transacción.' : detail,
          statusCode: 409,
        );
      default:
        if (response.statusCode >= 500) {
          throw TransaccionException(
            'Error del servidor.',
            statusCode: response.statusCode,
          );
        }
        throw TransaccionException(
          'Error al $action: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
    }
  }

  PaginatedTransaccionResponse _parsePaginatedResponse(
    http.Response response, {
    required String action,
  }) {
    if (response.statusCode == 200) {
      return PaginatedTransaccionResponse.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    switch (response.statusCode) {
      case 401:
        throw TransaccionException('Sesión expirada.', statusCode: 401);
      case 403:
        throw TransaccionException(
          'No tienes permiso para $action.',
          statusCode: 403,
        );
      case 404:
        throw TransaccionException('Recurso no encontrado.', statusCode: 404);
      case 409:
        throw TransaccionException(
          'Conflicto al procesar la consulta.',
          statusCode: 409,
        );
      default:
        if (response.statusCode >= 500) {
          throw TransaccionException(
            'Error del servidor.',
            statusCode: response.statusCode,
          );
        }
        throw TransaccionException(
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
