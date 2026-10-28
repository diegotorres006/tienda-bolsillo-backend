/// Abstracción para obtener el token FCM del dispositivo.
/// Encapsula el proveedor concreto (Firebase, stub de tests, etc.).
abstract interface class IFcmTokenProvider {
  /// Solicita permisos si es necesario y devuelve el token FCM actual.
  /// Retorna null si los permisos fueron denegados o Firebase no está disponible.
  Future<String?> getToken();
}
