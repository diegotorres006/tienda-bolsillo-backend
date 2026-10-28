import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';

class ImageException implements Exception {
  final String message;
  final int? statusCode;

  ImageException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ImageService {
  final http.Client _client;
  final String _baseUrl;

  ImageService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  Future<Uint8List> getImageBytes(String imageId) =>
      fetchImageBytes(_client, Uri.parse('$_baseUrl/images/$imageId'));

  void dispose() => _client.close();
}
