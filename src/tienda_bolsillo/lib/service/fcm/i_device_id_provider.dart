/// Abstracción para obtener el identificador estable de esta instalación
/// de la app -- independiente del token FCM, que puede rotar sin que el
/// dispositivo pierda su identidad.
abstract interface class IDeviceIdProvider {
  /// Devuelve el device_id de esta instalación, generándolo y
  /// persistiéndolo la primera vez que se llama. El mismo valor se
  /// devuelve en cada llamada posterior mientras la app siga instalada.
  Future<String> getDeviceId();
}
