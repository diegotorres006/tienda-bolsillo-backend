import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/banner_model.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';

class BannerException implements Exception {
  final String message;
  final int? statusCode;

  BannerException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class BannerService {
  final http.Client _client;
  final String _baseUrl;

  BannerService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  Future<List<BannerModel>> getActiveBanners() =>
      _getBannerList(Uri.parse('$_baseUrl/banners/active'));

  Future<Uint8List> getBannerImageBytes(String bannerId) =>
      fetchImageBytes(_client, Uri.parse('$_baseUrl/banners/$bannerId/imagen'));

  Future<List<BannerModel>> _getBannerList(Uri uri) async {
    try {
      debugPrint('[BannerService] GET $uri');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw BannerException(
              'Tiempo de espera agotado. Intenta de nuevo.',
            ),
          );

      debugPrint('[BannerService] Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        return _parseBannerListResponse(response.body);
      }

      throw _mapHttpError(response.statusCode, response.body);
    } on BannerException {
      rethrow;
    } catch (e) {
      debugPrint('[BannerService] Error: $e');
      throw BannerException('Error de conexion: $e');
    }
  }

  List<BannerModel> _parseBannerListResponse(String body) {
    final decoded = jsonDecode(body);
    final list = switch (decoded) {
      List<dynamic> items => items,
      Map<String, dynamic> data when data['items'] is List =>
        data['items'] as List<dynamic>,
      Map<String, dynamic> data when data['banners'] is List =>
        data['banners'] as List<dynamic>,
      Map<String, dynamic> data when data['data'] is List =>
        data['data'] as List<dynamic>,
      _ => const <dynamic>[],
    };

    return list.whereType<Map<String, dynamic>>().map(_parseBanner).toList();
  }

  BannerModel _parseBanner(Map<String, dynamic> json) =>
      BannerModel.fromJson(json);

  BannerException _mapHttpError(int statusCode, String body) {
    if (statusCode == 401) {
      return BannerException(
        'Sesion expirada. Inicia sesion nuevamente.',
        statusCode: 401,
      );
    }
    return BannerException(
      _extractErrorMessage(body) ??
          'Error al procesar banners: HTTP $statusCode',
      statusCode: statusCode,
    );
  }

  String? _extractErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String && detail.isNotEmpty) return detail;
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map<String, dynamic>) {
            final msg = first['msg']?.toString();
            if (msg != null && msg.isNotEmpty) return msg;
          }
        }
        final message = decoded['message']?.toString();
        if (message != null && message.isNotEmpty) return message;
      }
    } catch (_) {}
    return null;
  }

  void dispose() => _client.close();
}
