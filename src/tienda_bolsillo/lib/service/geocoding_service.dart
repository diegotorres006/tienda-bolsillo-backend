import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as native_geocoding;
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/utils/location_utils.dart';

class GeocodingSuggestion {
  final String label;
  final double lat;
  final double lng;

  const GeocodingSuggestion({
    required this.label,
    required this.lat,
    required this.lng,
  });
}

/// Busca direcciones por texto para el selector de mapa. Nominatim
/// (OpenStreetMap) es la fuente principal — gratis, sin API key, consistente
/// con los tiles OSM que ya usa la app. Si Nominatim falla o no responde
/// (sin red hacia su servidor, timeout, límite de tasa), cae al
/// geocodificador nativo del dispositivo como respaldo.
///
/// Importante: usa un `http.Client` plano, no `AuthenticatedHttpClient` —
/// Nominatim es un host de terceros y no debe recibir el token de
/// autenticación de la app.
class GeocodingService {
  final http.Client _client = http.Client();
  final Map<String, List<GeocodingSuggestion>> _cache = {};

  // Bounding box aproximado alrededor de Cuenca, Ecuador, para sesgar
  // resultados sin excluir el resto del país (bounded=0).
  static const double _viewboxMinLon = cuencaLon - 0.5;
  static const double _viewboxMinLat = cuencaLat - 0.5;
  static const double _viewboxMaxLon = cuencaLon + 0.5;
  static const double _viewboxMaxLat = cuencaLat + 0.5;

  Future<List<GeocodingSuggestion>> search(String query) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return [];

    final cached = _cache[normalized];
    if (cached != null) return cached;

    try {
      final results = await _searchNominatim(query);
      if (results.isNotEmpty) {
        _cache[normalized] = results;
        return results;
      }
      return results;
    } catch (e) {
      debugPrint(
        '[GeocodingService] Nominatim falló, usando fallback nativo: $e',
      );
      final fallback = await _searchNativeFallback(query);
      _cache[normalized] = fallback;
      return fallback;
    }
  }

  Future<List<GeocodingSuggestion>> _searchNominatim(String query) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'limit': '5',
      'countrycodes': 'ec',
      'viewbox':
          '$_viewboxMinLon,$_viewboxMinLat,$_viewboxMaxLon,$_viewboxMaxLat',
      'bounded': '0',
    });

    final response = await _client
        .get(
          uri,
          headers: const {
            'User-Agent': 'TiendaBolsillo/1.0 (soporte@tiendabolsillo.app)',
          },
        )
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) {
      throw Exception('Nominatim respondió HTTP ${response.statusCode}');
    }

    final List<dynamic> data = jsonDecode(response.body);
    return data
        .map((e) {
          final lat = double.tryParse(e['lat']?.toString() ?? '');
          final lon = double.tryParse(e['lon']?.toString() ?? '');
          if (lat == null || lon == null) return null;
          return GeocodingSuggestion(
            label: e['display_name']?.toString() ?? query,
            lat: lat,
            lng: lon,
          );
        })
        .whereType<GeocodingSuggestion>()
        .toList();
  }

  /// Respaldo con el geocodificador nativo del SO (Apple en iOS, Google
  /// Play services en Android; sin API key). A diferencia de Nominatim, no
  /// da una lista de candidatos en vivo — devuelve como máximo 1 resultado,
  /// así que este camino se comporta más como "buscar y saltar" que
  /// autocompletar.
  Future<List<GeocodingSuggestion>> _searchNativeFallback(String query) async {
    try {
      final locations = await native_geocoding.locationFromAddress(query);
      if (locations.isEmpty) return [];
      final first = locations.first;
      return [
        GeocodingSuggestion(
          label: query,
          lat: first.latitude,
          lng: first.longitude,
        ),
      ];
    } catch (e) {
      debugPrint('[GeocodingService] Fallback nativo también falló: $e');
      return [];
    }
  }
}
