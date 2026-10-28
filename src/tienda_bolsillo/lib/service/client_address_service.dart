import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';

class ClientAddressException implements Exception {
  final String message;
  ClientAddressException(this.message);
  @override
  String toString() => message;
}

class ClientAddressService {
  final http.Client _client;
  final String _baseUrl;

  ClientAddressService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  // ── Client Addresses ────────────────────────────────────────────────────────

  Future<List<ClienteDireccionModel>> listAddresses() async {
    final uri = Uri.parse('$_baseUrl/client-addresses');
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final items = body['items'] as List<dynamic>;
      return items
          .map((e) => ClienteDireccionModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ClientAddressException(
      'Error al cargar direcciones (${response.statusCode})',
    );
  }

  /// Provincia, cantón y parroquia no se envían: el backend las deriva de la
  /// coordenada. Las calles son opcionales; la ubicación y la referencia no.
  Future<ClienteDireccionModel> createAddress({
    required double latitud,
    required double longitud,
    required String referencia,
    String? callePrincipal,
    String? calleSecundaria,
    String? numeroCasa,
    bool esPrincipal = false,
  }) async {
    final uri = Uri.parse('$_baseUrl/client-addresses');
    final body = jsonEncode({
      'latitud': latitud,
      'longitud': longitud,
      'referencia': referencia,
      if (callePrincipal != null) 'calle_principal': callePrincipal,
      if (calleSecundaria != null) 'calle_secundaria': calleSecundaria,
      if (numeroCasa != null) 'numero_casa': numeroCasa,
      'es_principal': esPrincipal,
    });
    final response = await _client
        .post(uri, body: body)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 201) {
      return ClienteDireccionModel.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    _throwFromResponse(response, 'crear dirección');
  }

  Future<ClienteDireccionModel> updateAddress(
    int id, {
    double? latitud,
    double? longitud,
    String? callePrincipal,
    String? calleSecundaria,
    String? numeroCasa,
    String? referencia,
    bool? esPrincipal,
  }) async {
    final uri = Uri.parse('$_baseUrl/client-addresses/$id');
    final payload = <String, dynamic>{};
    if (latitud != null) payload['latitud'] = latitud;
    if (longitud != null) payload['longitud'] = longitud;
    if (callePrincipal != null) payload['calle_principal'] = callePrincipal;
    if (calleSecundaria != null) payload['calle_secundaria'] = calleSecundaria;
    if (numeroCasa != null) payload['numero_casa'] = numeroCasa;
    if (referencia != null) payload['referencia'] = referencia;
    if (esPrincipal != null) payload['es_principal'] = esPrincipal;
    final response = await _client
        .put(uri, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      return ClienteDireccionModel.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    _throwFromResponse(response, 'actualizar dirección');
  }

  Future<void> deleteAddress(int id) async {
    final uri = Uri.parse('$_baseUrl/client-addresses/$id');
    final response = await _client
        .delete(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 204) return;
    _throwFromResponse(response, 'eliminar dirección');
  }

  // ── Geo ─────────────────────────────────────────────────────────────────────

  Future<List<GeoItemModel>> getProvincias() async {
    final uri = Uri.parse('$_baseUrl/ubicaciones/provincias');
    try {
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        debugPrint('[AddressService] Provincias recibidas: ${list.length}');
        return list
            .map((e) => GeoItemModel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      debugPrint(
        '[AddressService] Fallo al cargar provincias: ${response.statusCode}',
      );
      throw ClientAddressException('Error al cargar provincias');
    } catch (e) {
      debugPrint('[AddressService] Excepción cargando provincias: $e');
      rethrow;
    }
  }

  Future<List<GeoItemModel>> getCantones(int provinciaId) async {
    final uri = Uri.parse(
      '$_baseUrl/ubicaciones/provincias/$provinciaId/cantones',
    );
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list
          .map((e) => GeoItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ClientAddressException('Error al cargar cantones');
  }

  Future<List<GeoItemModel>> getParroquias(int cantonId) async {
    final uri = Uri.parse(
      '$_baseUrl/ubicaciones/cantones/$cantonId/parroquias',
    );
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list
          .map((e) => GeoItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ClientAddressException('Error al cargar parroquias');
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

  Never _throwFromResponse(http.Response response, String action) {
    String detail = 'Error al $action (${response.statusCode})';
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      detail = body['detail'] as String? ?? detail;
    } catch (_) {}
    throw ClientAddressException(detail);
  }
}
