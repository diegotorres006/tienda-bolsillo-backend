import 'package:shared_preferences/shared_preferences.dart';

import 'i_registration_persistence.dart';

/// Implementación de [IRegistrationPersistence] sobre SharedPreferences.
///
/// Responsabilidad única: persistir y leer la bandera de registro pendiente,
/// una por cada [userId] (ver [IRegistrationPersistence]).
/// Convención: la ausencia de la clave se interpreta como "pendiente"
/// para garantizar el registro en instalaciones nuevas.
class SharedPrefsRegistrationPersistence implements IRegistrationPersistence {
  static const _kPendingKeyPrefix = 'fcm_pending_registration_';
  static const _kTokenKeyPrefix = 'fcm_last_registered_token_';

  @override
  Future<bool> hasPendingRegistration(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_kPendingKeyPrefix$userId') ?? true;
  }

  @override
  Future<void> markPending(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_kPendingKeyPrefix$userId', true);
  }

  @override
  Future<void> markRegistered(int userId, {required String token}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_kPendingKeyPrefix$userId', false);
    await prefs.setString('$_kTokenKeyPrefix$userId', token);
  }

  @override
  Future<String?> getLastRegisteredToken(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_kTokenKeyPrefix$userId');
  }
}
