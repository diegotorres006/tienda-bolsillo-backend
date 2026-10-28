import 'package:geolocator/geolocator.dart';

enum GpsCaptureFailure {
  permissionDenied,
  permissionDeniedForever,
  positionUnavailable,
}

class GpsCaptureException implements Exception {
  final GpsCaptureFailure failure;
  final Object? cause;

  const GpsCaptureException(this.failure, [this.cause]);

  @override
  String toString() => 'GpsCaptureException($failure, $cause)';
}

/// true si el permiso de ubicación ya está concedido — no lo solicita.
Future<bool> hasLocationPermissionGranted() async {
  final permission = await Geolocator.checkPermission();
  return permission == LocationPermission.always ||
      permission == LocationPermission.whileInUse;
}

/// Verifica/solicita permiso y obtiene la posición actual del dispositivo.
/// Única implementación de este flujo en la app.
Future<Position> captureCurrentPosition() async {
  LocationPermission permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    throw const GpsCaptureException(GpsCaptureFailure.permissionDeniedForever);
  }
  if (permission == LocationPermission.denied) {
    throw const GpsCaptureException(GpsCaptureFailure.permissionDenied);
  }
  try {
    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  } catch (e) {
    throw GpsCaptureException(GpsCaptureFailure.positionUnavailable, e);
  }
}
