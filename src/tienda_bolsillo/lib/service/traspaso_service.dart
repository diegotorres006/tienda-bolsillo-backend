import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/models/traspaso_model.dart';

class TraspasoException implements Exception {
  final String message;
  final int? statusCode;

  TraspasoException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Traslado de pedidos entre locales de la misma red (Fase 4 / HU-2c): una
/// propuesta con ventana de 10 minutos, nunca "avisar y ya".
class TraspasoService {
  final http.Client _client;
  final String _baseUrl;

  TraspasoService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  /// [ofertaId] no nulo traslada la Oferta ya activa que ese local envió
  /// para esta solicitud (Brecha 7, escenario alternativo); nulo traslada
  /// la Solicitud antes de ofertar.
  Future<Traspaso> crearTraspaso(
    int solicitudId,
    int destinoLocalId, {
    int? ofertaId,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/requests/$solicitudId/transfer');
      final response = await _client
          .post(
            uri,
            body: jsonEncode({
              'destino_local_id': destinoLocalId,
              if (ofertaId != null) 'oferta_id': ofertaId,
            }),
          )
          .timeout(const Duration(seconds: 30));

      return _parse(response, 201, (data) => Traspaso.fromJson(data));
    } on TraspasoException {
      rethrow;
    } catch (e) {
      throw TraspasoException(AppErrorMessages.networkError);
    }
  }

  Future<List<Traspaso>> listarPendientes() async {
    try {
      final uri = Uri.parse('$_baseUrl/transfers/pending');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw TraspasoException(
          _extractDetail(response) ??
              'No se pudieron cargar los traslados pendientes',
          statusCode: response.statusCode,
        );
      }
      final items = jsonDecode(response.body) as List<dynamic>;
      return items
          .map((item) => Traspaso.fromJson(item as Map<String, dynamic>))
          .toList();
    } on TraspasoException {
      rethrow;
    } catch (e) {
      throw TraspasoException(AppErrorMessages.networkError);
    }
  }

  Future<Traspaso> ackTraspaso(int traspasoId) async {
    try {
      final uri = Uri.parse('$_baseUrl/transfers/$traspasoId/ack');
      final response = await _client
          .post(uri)
          .timeout(const Duration(seconds: 30));

      return _parse(response, 200, (data) => Traspaso.fromJson(data));
    } on TraspasoException {
      rethrow;
    } catch (e) {
      throw TraspasoException(AppErrorMessages.networkError);
    }
  }

  Future<Traspaso> declinarTraspaso(int traspasoId) async {
    try {
      final uri = Uri.parse('$_baseUrl/transfers/$traspasoId/decline');
      final response = await _client
          .post(uri)
          .timeout(const Duration(seconds: 30));

      return _parse(response, 200, (data) => Traspaso.fromJson(data));
    } on TraspasoException {
      rethrow;
    } catch (e) {
      throw TraspasoException(AppErrorMessages.networkError);
    }
  }

  Future<List<CadenaEscalamientoItem>> getCadenaEscalamiento() async {
    try {
      final uri = Uri.parse('$_baseUrl/stores/escalation-chain');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw TraspasoException(
          _extractDetail(response) ??
              'No se pudo cargar la cadena de escalamiento',
          statusCode: response.statusCode,
        );
      }
      final items = jsonDecode(response.body) as List<dynamic>;
      return items
          .map(
            (item) =>
                CadenaEscalamientoItem.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } on TraspasoException {
      rethrow;
    } catch (e) {
      throw TraspasoException(AppErrorMessages.networkError);
    }
  }

  Future<List<CadenaEscalamientoItem>> setCadenaEscalamiento(
    List<int> localIds,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/stores/escalation-chain');
      final response = await _client
          .put(uri, body: jsonEncode({'local_ids': localIds}))
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw TraspasoException(
          _extractDetail(response) ??
              'No se pudo guardar la cadena de escalamiento',
          statusCode: response.statusCode,
        );
      }
      final items = jsonDecode(response.body) as List<dynamic>;
      return items
          .map(
            (item) =>
                CadenaEscalamientoItem.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } on TraspasoException {
      rethrow;
    } catch (e) {
      throw TraspasoException(AppErrorMessages.networkError);
    }
  }

  T _parse<T>(
    http.Response response,
    int successStatus,
    T Function(Map<String, dynamic>) onSuccess,
  ) {
    if (response.statusCode == successStatus) {
      return onSuccess(jsonDecode(response.body) as Map<String, dynamic>);
    }
    throw TraspasoException(
      _extractDetail(response) ?? 'Ocurrió un error inesperado',
      statusCode: response.statusCode,
    );
  }

  String? _extractDetail(http.Response response) {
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
