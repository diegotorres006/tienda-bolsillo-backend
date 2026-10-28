import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tienda_bolsillo/core/session/registration_draft.dart';

/// Persiste el borrador del formulario de registro de cliente para que no
/// se pierda si la app se cierra antes de ingresar el código de
/// verificación de email -- mismo patrón que `SavedAccountsService`.
class RegistrationDraftService {
  static const _storageKey = 'registration_draft_v1';

  final FlutterSecureStorage _storage;

  RegistrationDraftService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  Future<RegistrationDraft?> load() async {
    final raw = await _storage.read(key: _storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return RegistrationDraft.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(RegistrationDraft draft) async {
    if (draft.isEmpty) {
      await clear();
      return;
    }
    await _storage.write(key: _storageKey, value: jsonEncode(draft.toJson()));
  }

  Future<void> clear() async {
    await _storage.delete(key: _storageKey);
  }
}
