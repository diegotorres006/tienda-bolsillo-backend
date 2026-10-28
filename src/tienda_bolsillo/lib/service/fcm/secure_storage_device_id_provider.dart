import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'i_device_id_provider.dart';

/// Implementación de [IDeviceIdProvider] sobre almacenamiento cifrado.
///
/// Genera un UUID v4 una sola vez por instalación -- reinstalar la app
/// sin restaurar un backup del almacenamiento seguro genera un device_id
/// nuevo, que es el comportamiento esperado (nueva instalación = nuevo
/// dispositivo). Se cachea en memoria para no leer el storage seguro en
/// cada llamada.
class SecureStorageDeviceIdProvider implements IDeviceIdProvider {
  static const _storageKey = 'device_id_v1';

  final FlutterSecureStorage _storage;
  final Uuid _uuid;
  String? _cached;

  SecureStorageDeviceIdProvider({FlutterSecureStorage? storage, Uuid? uuid})
    : _storage = storage ?? const FlutterSecureStorage(),
      _uuid = uuid ?? const Uuid();

  @override
  Future<String> getDeviceId() async {
    final cached = _cached;
    if (cached != null) return cached;

    final existing = await _storage.read(key: _storageKey);
    if (existing != null && existing.isNotEmpty) {
      _cached = existing;
      return existing;
    }

    final generated = _uuid.v4();
    await _storage.write(key: _storageKey, value: generated);
    _cached = generated;
    return generated;
  }
}
