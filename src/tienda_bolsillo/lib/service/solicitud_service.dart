import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/nota_interna_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';

class SolicitudException implements Exception {
  final String message;
  final int? statusCode;

  /// Código de negocio cuando el backend manda un detail estructurado
  /// (ej. `SIN_COBERTURA_EN_RADIO`), para reaccionar más allá del texto.
  final String? codigo;

  SolicitudException(this.message, {this.statusCode, this.codigo});

  @override
  String toString() => message;
}

/// El pedido no alcanzaría a ningún negocio desde la ubicación elegida.
const String kSinCoberturaEnRadio = 'SIN_COBERTURA_EN_RADIO';

class SolicitudService {
  final http.Client _client;
  final String _baseUrl;

  SolicitudService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  Future<SolicitudResponse> createRequest(
    SolicitudCreateRequest request,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests');

      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => SolicitudResponse.fromJson(data),
        action: 'crear pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<List<CategoriaOption>> getActiveCategories() async {
    try {
      final uri = Uri.parse('$_baseUrl/categorias');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as List<dynamic>;
        return body
            .map((e) => CategoriaOption.fromJson(e as Map<String, dynamic>))
            .toList();
      }

      _parseResponse(
        response,
        onSuccess: (_) => null,
        action: 'obtener categorias',
      );
      return [];
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  /// Obtiene las ofertas aceptadas pendientes de pago del cliente (una sola query, sin N+1)
  Future<PaginatedOfertasPendientesPagoResponse> getOfertasPendientesPago({
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/requests/mis-ofertas-pendientes-pago?page=$page&limit=$limit',
      );
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );
      return _parseResponse(
        response,
        onSuccess: (data) =>
            PaginatedOfertasPendientesPagoResponse.fromJson(data),
        action: 'obtener ofertas pendientes de pago',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<PaginatedSolicitudesResponse> getMyRequests({
    int page = 1,
    int limit = 10,
    List<String>? estados,
  }) async {
    try {
      final estadoParams = estados?.map((e) => 'estado=$e').join('&') ?? '';
      final uri = Uri.parse(
        '$_baseUrl/requests/my-requests?page=$page&limit=$limit'
        '${estadoParams.isNotEmpty ? '&$estadoParams' : ''}',
      );

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => PaginatedSolicitudesResponse.fromJson(data),
        action: 'obtener pedidos',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<PaginatedSolicitudesResponse> getAvailableRequests({
    int page = 1,
    int limit = 10,
    bool excludeMine = true,
    String estado = 'ACTIVO',
    String? tipoSolicitud,
    String? fechaDesde,
    String? fechaHasta,
    bool soloVigentes = true,
    String orden = 'recientes',
  }) async {
    try {
      final queryParams = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        'exclude_mine': excludeMine.toString(),
        'estado': estado,
        'solo_vigentes': soloVigentes.toString(),
        'orden': orden,
        if (tipoSolicitud != null) 'tipo_solicitud': tipoSolicitud,
        if (fechaDesde != null) 'fecha_desde': fechaDesde,
        if (fechaHasta != null) 'fecha_hasta': fechaHasta,
      };

      final uri = Uri.parse(
        '$_baseUrl/requests',
      ).replace(queryParameters: queryParams);

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => PaginatedSolicitudesResponse.fromJson(data),
        action: 'obtener pedidos',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<SolicitudResponse> getRequestById(int solicitudId) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => SolicitudResponse.fromJson(data),
        action: 'obtener pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  /// Bandeja compartida por red: reclama la solicitud por 15 minutos para
  /// que otro local no la oferte a la vez. Un 409 significa que ya está reclamada.
  Future<void> reclamarSolicitud(int solicitudId) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/claim');

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      _parseResponse(
        response,
        onSuccess: (data) => data,
        action: 'reclamar el pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  /// Hilo de notas internas de la red sobre esta solicitud (Fase 3, HU-2b):
  /// coordinación entre el dueño y sus sucursales, invisible para el cliente.
  Future<List<NotaInterna>> getRequestNotes(int solicitudId) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/notes');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      if (response.statusCode != 200) {
        final detail = _extractDetail(response);
        throw SolicitudException(
          detail.isEmpty ? 'No se pudieron cargar las notas' : detail,
          statusCode: response.statusCode,
        );
      }

      final items = jsonDecode(response.body) as List<dynamic>;
      return items
          .map((item) => NotaInterna.fromJson(item as Map<String, dynamic>))
          .toList();
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<NotaInterna> addRequestNote(int solicitudId, String mensaje) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/notes');
      final response = await _client
          .post(uri, body: jsonEncode({'mensaje': mensaje}))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => NotaInterna.fromJson(data),
        action: 'agregar la nota',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<SolicitudResponse> updateRequest(
    int solicitudId,
    SolicitudUpdateRequest updates,
  ) async {
    try {
      if (!updates.hasUpdates) {
        throw SolicitudException('No hay cambios para actualizar.');
      }

      final uri = Uri.parse('$_baseUrl/requests/$solicitudId');

      final response = await _client
          .put(uri, body: jsonEncode(updates.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => SolicitudResponse.fromJson(data),
        action: 'actualizar pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<SolicitudResponse> closeRequest(int solicitudId) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/close');

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => SolicitudResponse.fromJson(data),
        action: 'cerrar pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  /// Revive un pedido vencido o cancelado con un plazo nuevo, reusando la
  /// foto, las categorías y la dirección.
  Future<SolicitudResponse> republicarRequest(int solicitudId) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/republicar');

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => SolicitudResponse.fromJson(data),
        action: 'republicar pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  /// El proveedor descarta una solicitud sin ofertarla: deja de aparecer
  /// en `getAvailableRequests`. Idempotente del lado del backend.
  Future<void> descartarSolicitud(int solicitudId) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/descartar');

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      _parseResponse(
        response,
        onSuccess: (_) => null,
        action: 'descartar pedido',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<OfertasOrdenadasPaginadasResponse> getRequestOffers(
    int solicitudId, {
    OrdenOfertas orden = OrdenOfertas.mejorPrecio,
    ModalidadEntrega modalidad = ModalidadEntrega.todas,
    int page = 1,
    int limit = 10,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/offers').replace(
        queryParameters: {
          'orden': orden.value,
          'modalidad': modalidad.value,
          'page': page.toString(),
          'limit': limit.toString(),
        },
      );

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertasOrdenadasPaginadasResponse.fromJson(data),
        action: 'obtener ofertas',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<OfertaOrdenada> getRequestOfferDetail(
    int solicitudId,
    int ofertaId,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/offers/$ofertaId');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaOrdenada.fromJson(data),
        action: 'obtener detalle de oferta',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<OfertaOrdenada> acceptRequestOffer(
    int solicitudId,
    int ofertaId,
    TipoEntregaOfertaEnum tipoEntrega,
  ) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/requests/$solicitudId/offers/$ofertaId/accept',
      );
      final request = OfertaAcceptRequest(tipoEntrega: tipoEntrega);

      final response = await _client
          .post(uri, body: jsonEncode(request.toJson()))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaOrdenada.fromJson(data),
        action: 'aceptar oferta',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<OfertaOrdenada> rejectRequestOffer(
    int solicitudId,
    int ofertaId,
  ) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/requests/$solicitudId/offers/$ofertaId/reject',
      );

      final response = await _client
          .post(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw SolicitudException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      return _parseResponse(
        response,
        onSuccess: (data) => OfertaOrdenada.fromJson(data),
        action: 'rechazar oferta',
      );
    } on SolicitudException {
      rethrow;
    } catch (e) {
      throw SolicitudException(AppErrorMessages.networkError);
    }
  }

  Future<Uint8List> getRequestImageBytes(String imagenId) => fetchImageBytes(
    _client,
    Uri.parse('$_baseUrl/requests/images/$imagenId'),
  );

  T _parseResponse<T>(
    http.Response response, {
    required T Function(Map<String, dynamic>) onSuccess,
    required String action,
  }) {
    if (response.statusCode == 200 || response.statusCode == 201) {
      return onSuccess(jsonDecode(response.body) as Map<String, dynamic>);
    }

    String detail = _extractDetail(response);
    final codigo = _extractCodigo(response);
    detail = _toFriendlyDetail(detail);

    switch (response.statusCode) {
      case 400:
        throw SolicitudException(
          detail.isEmpty ? 'Datos inválidos' : detail,
          statusCode: 400,
          codigo: codigo,
        );
      case 422:
        throw SolicitudException(
          detail.isEmpty
              ? 'Datos del formulario inválidos. Revisa los campos requeridos.'
              : detail,
          statusCode: 422,
          codigo: codigo,
        );
      case 401:
        throw SolicitudException(
          'Sesión expirada. Inicia sesión nuevamente.',
          statusCode: 401,
        );
      case 403:
        throw SolicitudException(
          'No tienes permiso para $action.',
          statusCode: 403,
        );
      case 404:
        throw SolicitudException('Recurso no encontrado.', statusCode: 404);
      case 409:
        throw SolicitudException(
          detail.isEmpty ? 'Conflicto al $action' : detail,
          statusCode: 409,
          codigo: codigo,
        );
      default:
        if (response.statusCode >= 500) {
          throw SolicitudException(
            'Error del servidor. Intenta más tarde.',
            statusCode: response.statusCode,
          );
        }
        throw SolicitudException(
          'Error al $action: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
    }
  }

  /// Lee `detail.codigo` cuando el backend responde con un detalle
  /// estructurado en vez de un texto plano.
  String? _extractCodigo(http.Response response) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      if (detail is Map<String, dynamic>) {
        final codigo = detail['codigo'];
        if (codigo is String && codigo.isNotEmpty) return codigo;
      }
    } catch (_) {}
    return null;
  }

  String _extractDetail(http.Response response) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      if (detail is String) return detail;
      if (detail is Map<String, dynamic>) {
        final message = detail['message'] ?? detail['mensaje'];
        if (message is String && message.isNotEmpty) return message;
      }
      // Formato Pydantic: lista de errores de validación
      if (detail is List && detail.isNotEmpty) {
        final msgs = detail
            .whereType<Map<String, dynamic>>()
            .map((e) => e['msg'] as String? ?? '')
            .where((m) => m.isNotEmpty)
            .toList();
        if (msgs.isNotEmpty) return msgs.join('. ');
      }
      return (body['message'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  String _toFriendlyDetail(String detail) {
    if (detail.isEmpty) return detail;

    final text = detail.toLowerCase();

    if (text.contains('categoria') &&
        text.contains('otro') &&
        text.contains('obligatorio')) {
      return 'Seleccionaste la categoría Otro. Describe qué producto o servicio buscas en el campo de especificación.';
    }

    if (text.contains('producto_y_servicio') &&
        text.contains('debes seleccionar')) {
      return 'Para PRODUCTO + SERVICIO, selecciona una categoría de productos y otra de servicios.';
    }

    if (text.contains('no coincide con las categorias seleccionadas')) {
      return 'El tipo de pedido no coincide con las categorías elegidas. Revisa la combinación seleccionada.';
    }

    if (text.contains('no existen o estan inactivas')) {
      return 'Alguna categoría seleccionada no está activa. Actualiza la lista e inténtalo de nuevo.';
    }

    // Mensajes de validación de Pydantic v2 (vienen en inglés)
    return _translatePydanticMessage(detail);
  }

  static final _pydanticPatterns = <RegExp, String Function(RegExpMatch)>{
    RegExp(
      r'string should have at least (\d+) characters?',
      caseSensitive: false,
    ): (m) =>
        'La descripción del pedido debe tener al menos ${m.group(1)} caracteres.',
    RegExp(
      r'string should have at most (\d+) characters?',
      caseSensitive: false,
    ): (m) =>
        'La descripción del pedido no puede superar ${m.group(1)} caracteres.',
    RegExp(
      r'value should be greater than or equal to ([\d.]+)',
      caseSensitive: false,
    ): (m) =>
        'El valor debe ser mayor o igual a ${m.group(1)}.',
    RegExp(
      r'value should be less than or equal to ([\d.]+)',
      caseSensitive: false,
    ): (m) =>
        'El valor debe ser menor o igual a ${m.group(1)}.',
    RegExp(r'field required', caseSensitive: false): (_) => 'Campo requerido.',
    RegExp(r'input should be a valid integer', caseSensitive: false): (_) =>
        'Debe ser un número entero.',
    RegExp(r'input should be a valid number', caseSensitive: false): (_) =>
        'Debe ser un número válido.',
    RegExp(
      r'list should have at least (\d+) items?',
      caseSensitive: false,
    ): (m) =>
        'Selecciona al menos ${m.group(1)} elemento.',
  };

  String _translatePydanticMessage(String detail) {
    for (final entry in _pydanticPatterns.entries) {
      final match = entry.key.firstMatch(detail);
      if (match != null) return entry.value(match);
    }
    return detail;
  }

  void dispose() => _client.close();
}
