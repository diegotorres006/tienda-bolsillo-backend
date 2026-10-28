import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/proveedor_direccion_model.dart';

class ProviderAddressException implements Exception {
  final String message;
  ProviderAddressException(this.message);
  @override
  String toString() => message;
}

class ProviderAddressService {
  final http.Client _client;
  final String _baseUrl;

  ProviderAddressService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  // ── Addresses ────────────────────────────────────────────────────────────────

  Future<List<ProveedorDireccionModel>> listAddresses(
    int localProveedorId,
  ) async {
    final uri = Uri.parse('$_baseUrl/addresses/').replace(
      queryParameters: {'local_proveedor_id': localProveedorId.toString()},
    );
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final items = body['items'] as List<dynamic>;
      return items
          .map(
            (e) => ProveedorDireccionModel.fromJson(e as Map<String, dynamic>),
          )
          .toList();
    }
    throw ProviderAddressException(
      'Error al cargar direcciones (${response.statusCode})',
    );
  }

  Future<ProveedorDireccionModel> createAddress({
    required int localProveedorId,
    required String tipoDireccion,
    required String referencia,
    required double latitud,
    required double longitud,
    int? provinciaId,
    int? cantonId,
    int? parroquiaId,
    String? avenidaPrincipal,
    String? avenidaSecundaria,
    String? numeroCasa,
    String? detalles,
    String? coordenadaGoogleMaps,
    bool esPrincipal = false,
  }) async {
    final uri = Uri.parse('$_baseUrl/addresses/');
    final payload = <String, dynamic>{
      'local_proveedor_id': localProveedorId,
      'tipo_direccion': tipoDireccion,
      'referencia': referencia,
      'latitud': latitud,
      'longitud': longitud,
      'es_principal': esPrincipal,
    };
    if (provinciaId != null) payload['provincia_id'] = provinciaId;
    if (cantonId != null) payload['canton_id'] = cantonId;
    if (parroquiaId != null) payload['parroquia_id'] = parroquiaId;
    if (avenidaPrincipal != null && avenidaPrincipal.isNotEmpty) {
      payload['avenida_principal'] = avenidaPrincipal;
    }
    if (avenidaSecundaria != null && avenidaSecundaria.isNotEmpty) {
      payload['avenida_secundaria'] = avenidaSecundaria;
    }
    if (numeroCasa != null && numeroCasa.isNotEmpty) {
      payload['numero_casa'] = numeroCasa;
    }
    if (detalles != null && detalles.isNotEmpty) payload['detalles'] = detalles;
    if (coordenadaGoogleMaps != null && coordenadaGoogleMaps.isNotEmpty) {
      payload['coordenada_google_maps'] = coordenadaGoogleMaps;
    }
    final response = await _client
        .post(uri, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 201) {
      return ProveedorDireccionModel.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    _throwFromResponse(response, 'crear dirección');
  }

  Future<ProveedorDireccionModel> updateAddress(
    int id, {
    String? tipoDireccion,
    String? referencia,
    double? latitud,
    double? longitud,
    int? provinciaId,
    int? cantonId,
    int? parroquiaId,
    String? avenidaPrincipal,
    String? avenidaSecundaria,
    String? numeroCasa,
    String? detalles,
    String? coordenadaGoogleMaps,
    bool? esPrincipal,
  }) async {
    final uri = Uri.parse('$_baseUrl/addresses/$id');
    final payload = <String, dynamic>{};
    if (tipoDireccion != null) payload['tipo_direccion'] = tipoDireccion;
    if (referencia != null) payload['referencia'] = referencia;
    if (latitud != null) payload['latitud'] = latitud;
    if (longitud != null) payload['longitud'] = longitud;
    if (provinciaId != null) payload['provincia_id'] = provinciaId;
    if (cantonId != null) payload['canton_id'] = cantonId;
    if (parroquiaId != null) payload['parroquia_id'] = parroquiaId;
    if (avenidaPrincipal != null) {
      payload['avenida_principal'] = avenidaPrincipal.isNotEmpty
          ? avenidaPrincipal
          : null;
    }
    if (avenidaSecundaria != null) {
      payload['avenida_secundaria'] = avenidaSecundaria.isNotEmpty
          ? avenidaSecundaria
          : null;
    }
    if (numeroCasa != null) {
      payload['numero_casa'] = numeroCasa.isNotEmpty ? numeroCasa : null;
    }
    if (detalles != null) {
      payload['detalles'] = detalles.isNotEmpty ? detalles : null;
    }
    if (coordenadaGoogleMaps != null) {
      payload['coordenada_google_maps'] = coordenadaGoogleMaps.isNotEmpty
          ? coordenadaGoogleMaps
          : null;
    }
    if (esPrincipal != null) payload['es_principal'] = esPrincipal;
    final response = await _client
        .put(uri, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      return ProveedorDireccionModel.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    _throwFromResponse(response, 'actualizar dirección');
  }

  Future<void> deleteAddress(int id) async {
    final uri = Uri.parse('$_baseUrl/addresses/$id');
    final response = await _client
        .delete(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 204) return;
    _throwFromResponse(response, 'eliminar dirección');
  }

  // ── Geo ──────────────────────────────────────────────────────────────────────

  Future<List<GeoItemModel>> getProvincias() async {
    final uri = Uri.parse('$_baseUrl/ubicaciones/provincias');
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list
          .map((e) => GeoItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ProviderAddressException('Error al cargar provincias');
  }

  Future<List<GeoItemModel>> getAllCantones() async {
    final uri = Uri.parse('$_baseUrl/ubicaciones/cantones');
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list
          .map((e) => GeoItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ProviderAddressException('Error al cargar ciudades');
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
    throw ProviderAddressException('Error al cargar cantones');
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
    throw ProviderAddressException('Error al cargar parroquias');
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

  Never _throwFromResponse(http.Response response, String action) {
    String detail = 'Error al $action (${response.statusCode})';
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      detail = body['detail'] as String? ?? detail;
    } catch (_) {}
    throw ProviderAddressException(detail);
  }
}
