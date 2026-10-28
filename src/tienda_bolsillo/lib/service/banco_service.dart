import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';

class BancoService {
  final http.Client _client = AuthenticatedHttpClient(http.Client());
  final String _baseUrl = ApiConfig.apiBaseUrl;

  Future<List<BancoInfo>> getBancos() async {
    final uri = Uri.parse('$_baseUrl/bancos/');
    try {
      debugPrint('[BancoService] Solicitando bancos a: $uri');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      debugPrint('[BancoService] Status respuesta: ${response.statusCode}');

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        debugPrint('[BancoService] Bancos recibidos: ${data.length}');
        return data.map((e) => BancoInfo.fromJson(e)).toList();
      } else {
        throw Exception(
          'Error al obtener bancos (HTTP ${response.statusCode})',
        );
      }
    } catch (e) {
      debugPrint('[BancoService] Error en getBancos: $e');
      rethrow;
    }
  }
}
