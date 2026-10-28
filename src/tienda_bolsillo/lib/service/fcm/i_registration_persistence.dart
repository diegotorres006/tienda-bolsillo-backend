/// Abstracción para persistir el estado del registro FCM entre sesiones.
/// Permite sobrevivir reinicios de app si el registro falla.
///
/// El estado se guarda por [userId]: el token FCM es del dispositivo, pero
/// la fila que lo asocia en el backend es por cuenta, así que un dispositivo
/// compartido entre varias cuentas (multirol) necesita rastrear el registro
/// de cada una por separado — de lo contrario la cuenta B "hereda" el
/// registro ya hecho por la cuenta A y nunca llega a registrarse de verdad.
abstract interface class IRegistrationPersistence {
  /// Retorna true si el dispositivo aún no está registrado para [userId]
  /// (o el registro falló). Devuelve true por defecto si el estado no fue
  /// establecido nunca para esta cuenta.
  Future<bool> hasPendingRegistration(int userId);

  /// Marca el registro como pendiente para [userId] (primer uso, logout o fallo).
  Future<void> markPending(int userId);

  /// Marca el registro como completado exitosamente para [userId], guardando
  /// [token] para poder detectar más adelante si el token vivo de Firebase
  /// cambió sin que nadie se enterara (rotación mientras la app no corría).
  Future<void> markRegistered(int userId, {required String token});

  /// Último token FCM que se registró con éxito contra el backend para
  /// [userId], o null si nunca se registró ninguno. Comparado contra el
  /// token vivo actual en [FcmRegistrationService.ensureRegistered] para
  /// detectar una rotación de token perdida sin depender solo de la bandera.
  Future<String?> getLastRegisteredToken(int userId);
}
