/// Abstracción para registrar y desregistrar tokens FCM en el backend.
/// Desacopla la lógica HTTP del orquestador de registro.
abstract interface class IFcmTokenRegistrar {
  /// Envía el token al backend asociándolo al usuario autenticado.
  /// [deviceId] identifica esta instalación de forma estable, independiente
  /// de [token] (que puede rotar).
  Future<void> registerToken(String token, String deviceId);

  /// Elimina el token del backend (llamar en logout).
  Future<void> unregisterToken(String token, String deviceId);

  /// Desactiva la cuenta autenticada en [deviceId] sin desregistrar el
  /// token ni afectar otras cuentas guardadas en el mismo dispositivo.
  /// Llamar al cambiar de cuenta sin cerrar sesión.
  Future<void> deactivateCurrentAccount(String deviceId);
}
