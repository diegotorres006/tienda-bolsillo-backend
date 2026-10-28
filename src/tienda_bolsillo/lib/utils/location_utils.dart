import 'dart:math';

// Restricción geográfica parametrizable — espejo del flag "activo" de
// `parametros_sistema.cobertura_cuenca` en el backend (ver
// utils/location_validation.py, migración 066). Por ahora está desactivada:
// el registro y la creación de pedidos aceptan cualquier ubicación en el
// mundo. El backend es la autoridad real; este chequeo del lado del
// cliente es solo un pre-check para fallar rápido sin ida y vuelta al
// servidor, así que debe mantenerse en el mismo estado que el backend.
const bool _coberturaActiva = false;

// Centro de Cuenca, Ecuador — público: también sirve como centro por
// defecto del selector de mapa cuando no hay coordenada previa ni GPS.
const double cuencaLat = -2.8960;
const double cuencaLon = -79.0052;
const double _cuencaRadiusKm = 25.0;

double _toRadians(double degrees) => degrees * pi / 180;

double _haversineDistanceKm(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  const double earthRadiusKm = 6371.0;
  final dLat = _toRadians(lat2 - lat1);
  final dLon = _toRadians(lon2 - lon1);
  final a =
      sin(dLat / 2) * sin(dLat / 2) +
      cos(_toRadians(lat1)) *
          cos(_toRadians(lat2)) *
          sin(dLon / 2) *
          sin(dLon / 2);
  final c = 2 * atan2(sqrt(a), sqrt(1 - a));
  return earthRadiusKm * c;
}

/// Retorna true si las coordenadas están dentro del radio de cobertura de
/// Cuenca, o siempre true si la restricción está desactivada.
bool isWithinCuencaCoverage(double lat, double lon) {
  if (!_coberturaActiva) return true;
  final distance = _haversineDistanceKm(cuencaLat, cuencaLon, lat, lon);
  return distance <= _cuencaRadiusKm;
}

/// Extrae lat/lng de un link de Google Maps que las trae explícitas en la
/// URL (ej. ".../@-2.9006,-79.0045,17z" o "?q=-2.9006,-79.0045"). No
/// resuelve links acortados (maps.app.goo.gl) porque eso requeriría seguir
/// la redirección con una llamada de red — si el link es corto, se le pide
/// al usuario el link largo en su lugar.
(double, double)? parseLatLngFromGoogleMapsLink(String url) {
  if (url.isEmpty) return null;
  for (final pattern in [
    RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'),
    RegExp(r'[?&]q=(-?\d+\.\d+),(-?\d+\.\d+)'),
  ]) {
    final match = pattern.firstMatch(url);
    if (match == null) continue;
    final lat = double.tryParse(match.group(1)!);
    final lng = double.tryParse(match.group(2)!);
    if (lat != null && lng != null) return (lat, lng);
  }
  return null;
}
