import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';

class OfertaException implements Exception {
  final String message;
  final int? statusCode;

  OfertaException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class OfertaService {
  final http.Client _client;
  final String _baseUrl;

  OfertaService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  /// Crea una nueva oferta. Requiere rol PROVEEDOR.
  Future<OfertaResponse> createOffer(OfertaCreateRequest request) async {
    try {
      final uri = Uri.parse('$_baseUrl/offers/');

      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaResponse.fromJson(data),
        action: 'crear oferta',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  /// Actualiza una oferta existente. Solo el proveedor propietario.
  Future<OfertaResponse> updateOffer(
    int offerId,
    OfertaUpdateRequest updates,
  ) async {
    try {
      if (!updates.hasUpdates) {
        throw OfertaException('No hay cambios para actualizar.');
      }

      final uri = Uri.parse('$_baseUrl/offers/$offerId');

      final response = await _client
          .put(uri, body: jsonEncode(updates.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaResponse.fromJson(data),
        action: 'actualizar oferta',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  /// Cancela una oferta propia, antes de que el cliente la haya aceptado.
  Future<OfertaResponse> cancelOffer(int offerId) async {
    try {
      final uri = Uri.parse('$_baseUrl/offers/$offerId/cancel');

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaResponse.fromJson(data),
        action: 'cancelar oferta',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  /// Confirma un pedido reservado: el proveedor se compromete a atenderlo y
  /// recién ahí el cliente puede pagar.
  ///
  /// Devuelve el estado resultante. Un 409 significa que el pedido ya no
  /// estaba esperando confirmación (venció o el cliente lo canceló).
  Future<String> confirmarPedido(int offerId) async {
    return _accionSobrePedido(offerId, 'confirmar', 'confirmar el pedido');
  }

  /// Rechaza un pedido reservado: la oferta queda cancelada y el cliente
  /// recupera las ofertas que estaban congeladas.
  Future<String> rechazarPedido(int offerId) async {
    return _accionSobrePedido(offerId, 'rechazar', 'rechazar el pedido');
  }

  Future<String> _accionSobrePedido(
    int offerId,
    String accion,
    String descripcionError,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/offers/$offerId/$accion');

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => data['estado'] as String? ?? '',
        action: descripcionError,
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  Future<PaginatedOfertasResponse> getMyOffers({
    int page = 1,
    int limit = 10,
    EstadoOfertaEnum? estado,
    List<EstadoOfertaEnum>? estados,
    int? solicitudId,
    DateTime? fechaDesde,
    DateTime? fechaHasta,
  }) async {
    try {
      final estadosFiltro = estados ?? (estado != null ? [estado] : null);
      final queryParams = <String, dynamic>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (estadosFiltro != null && estadosFiltro.isNotEmpty)
          'estado': estadosFiltro.map((e) => e.value).toList(),
        if (solicitudId != null) 'solicitud_id': solicitudId.toString(),
        if (fechaDesde != null) 'fecha_desde': _fmtDate(fechaDesde),
        if (fechaHasta != null) 'fecha_hasta': _fmtDate(fechaHasta),
      };

      final uri = Uri.parse(
        '$_baseUrl/offers/my-offers',
      ).replace(queryParameters: queryParams);

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => PaginatedOfertasResponse.fromJson(data),
        action: 'obtener ofertas',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  Future<OfertaResponse> getOfferById(int offerId) async {
    try {
      final uri = Uri.parse('$_baseUrl/offers/$offerId');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaResponse.fromJson(data),
        action: 'obtener oferta',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  /// Verifica los prerequisitos del proveedor para emitir ofertas
  /// (cuenta bancaria activa y local con coordenadas).
  Future<OfferReadiness> getOfferReadiness() async {
    try {
      final uri = Uri.parse('$_baseUrl/offers/readiness');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfferReadiness.fromJson(data),
        action: 'verificar requisitos',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  /// Distancia estimada al cliente, ANTES de crear la oferta -- para
  /// mostrarla mientras el proveedor decide el costo de envío.
  Future<DistanciaEstimada> getDistanciaEstimada({
    required int solicitudId,
    required int localId,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/offers/distancia'
        '?solicitud_id=$solicitudId&local_id=$localId',
      );

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () => throw OfertaException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => DistanciaEstimada.fromJson(data),
        action: 'calcular la distancia',
      );
    } on OfertaException {
      rethrow;
    } catch (e) {
      throw OfertaException(AppErrorMessages.networkError);
    }
  }

  Future<Uint8List> getOfferImageBytes(String imageId) =>
      fetchImageBytes(_client, Uri.parse('$_baseUrl/offers/images/$imageId'));

  Future<Uint8List> getOfferProformaBytes(int offerId) =>
      fetchImageBytes(_client, Uri.parse('$_baseUrl/offers/$offerId/proforma'));

  T _parseResponse<T>(
    http.Response response, {
    required T Function(Map<String, dynamic>) onSuccess,
    required String action,
  }) {
    if (response.statusCode == 200 || response.statusCode == 201) {
      return onSuccess(jsonDecode(response.body) as Map<String, dynamic>);
    }

    String detail = _extractDetail(response);

    switch (response.statusCode) {
      case 400:
        throw OfertaException(
          detail.isEmpty ? 'Datos inválidos' : detail,
          statusCode: 400,
        );
      case 401:
        throw OfertaException(
          'Sesión expirada. Inicia sesión nuevamente.',
          statusCode: 401,
        );
      case 403:
        throw OfertaException(
          detail.isEmpty ? 'No tienes permiso para $action.' : detail,
          statusCode: 403,
        );
      case 404:
        throw OfertaException('Recurso no encontrado.', statusCode: 404);
      case 422:
        throw OfertaException(
          detail.isEmpty ? 'Datos inválidos en el formulario' : detail,
          statusCode: 422,
        );
      default:
        if (response.statusCode >= 500) {
          throw OfertaException(
            'Error del servidor. Intenta más tarde.',
            statusCode: response.statusCode,
          );
        }
        throw OfertaException(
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

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void dispose() => _client.close();
}
