import 'package:flutter/foundation.dart';

import 'package:tienda_bolsillo/core/session/session_service.dart';

import 'backend_token_registrar.dart';
import 'firebase_token_provider.dart';
import 'i_device_id_provider.dart';
import 'i_fcm_token_provider.dart';
import 'i_fcm_token_registrar.dart';
import 'i_registration_persistence.dart';
import 'secure_storage_device_id_provider.dart';
import 'shared_prefs_registration_persistence.dart';

/// Orquestador de registro FCM resiliente.
///
/// Flujo:
///   1. [ensureRegistered] verifica la bandera persistida; si ya está registrado, no hace nada.
///   2. Si hay registro pendiente, obtiene el token y lo envía al backend.
///   3. En éxito → marca como registrado. En fallo → deja la bandera en "pendiente"
///      para reintentar en la próxima apertura de app.
///   4. [forceRegister] fuerza un nuevo registro (ej. rotación de token FCM).
///   5. [unregister] elimina el token del backend y resetea la bandera (logout).
class FcmRegistrationService {
  final IFcmTokenProvider _tokenProvider;
  final IFcmTokenRegistrar _registrar;
  final IRegistrationPersistence _persistence;
  final IDeviceIdProvider _deviceIdProvider;

  FcmRegistrationService({
    required IFcmTokenProvider tokenProvider,
    required IFcmTokenRegistrar registrar,
    required IRegistrationPersistence persistence,
    required IDeviceIdProvider deviceIdProvider,
  }) : _tokenProvider = tokenProvider,
       _registrar = registrar,
       _persistence = persistence,
       _deviceIdProvider = deviceIdProvider;

  /// Constructor de producción con las implementaciones por defecto.
  /// Usar como punto de composición en los call sites.
  factory FcmRegistrationService.defaultInstance() => FcmRegistrationService(
    tokenProvider: FirebaseTokenProvider(),
    registrar: BackendTokenRegistrar(),
    persistence: SharedPrefsRegistrationPersistence(),
    deviceIdProvider: SecureStorageDeviceIdProvider(),
  );

  /// Registra el dispositivo para [userId] si hace falta. Seguro de llamar
  /// en cualquier momento (arranque, resume, login): nunca lanza excepciones
  /// al caller.
  ///
  /// Autocurativo: no confía solo en la bandera "ya registrado". Firebase
  /// rota el token FCM periódicamente, y si esa rotación ocurre mientras el
  /// proceso de la app no está vivo para escuchar `onTokenRefresh`, la
  /// bandera queda en "registrado" con un token que ya no es el vigente --
  /// el backend sigue mandando push a un token muerto, en silencio, sin que
  /// nada lo detecte. Antes de este fix, el único arreglo era un logout
  /// (que fuerza `markPending`) seguido de login. Ahora se compara el token
  /// vivo actual contra el último que se registró con éxito en cada
  /// llamada, así que un `ensureRegistered` de rutina (resume de la app) ya
  /// alcanza para repararlo solo.
  Future<void> ensureRegistered(int userId) async {
    try {
      if (!SessionService().isAuthenticated) {
        debugPrint('[FCM] ensureRegistered abortado: sesión no autenticada');
        return;
      }

      final token = await _tokenProvider.getToken();
      if (token == null) {
        debugPrint(
          '[FCM] getToken devolvió null — se reintentará en la próxima apertura',
        );
        return;
      }

      final pending = await _persistence.hasPendingRegistration(userId);
      final lastToken = await _persistence.getLastRegisteredToken(userId);
      if (!pending && lastToken == token) return;

      // Re-chequear justo antes del POST: la sesión pudo cerrarse mientras
      // esperábamos Firebase/persistencia (logout, refresh fallido, cambio
      // de cuenta concurrente) -- sin esto, el request sale sin token y el
      // backend responde 403 "Not authenticated" en vez de reintentar solo.
      if (!SessionService().isAuthenticated) {
        debugPrint(
          '[FCM] ensureRegistered abortado antes del POST: sesión ya no autenticada',
        );
        return;
      }

      final deviceId = await _deviceIdProvider.getDeviceId();
      await _registrar.registerToken(token, deviceId);
      await _persistence.markRegistered(userId, token: token);
      debugPrint('[FCM] Dispositivo registrado correctamente');
    } catch (e, st) {
      await _persistence.markPending(userId);
      debugPrint(
        '[FCM] Registro fallido — se reintentará en la próxima apertura\n$e\n$st',
      );
    }
  }

  /// Fuerza un nuevo registro para [userId] ignorando la bandera persistida.
  /// Usar al cambiar de cuenta o cuando Firebase rota el token ([onTokenRefresh]).
  Future<void> forceRegister(int userId) async {
    await _persistence.markPending(userId);
    await ensureRegistered(userId);
  }

  /// Desregistra el dispositivo del backend y marca el estado como pendiente
  /// para [userId]. Llamar en logout para que el próximo inicio de sesión
  /// registre de nuevo. Nunca lanza excepciones al caller.
  Future<void> unregister(int userId) async {
    try {
      final token = await _tokenProvider.getToken();
      if (token != null) {
        final deviceId = await _deviceIdProvider.getDeviceId();
        await _registrar.unregisterToken(token, deviceId);
      }
    } catch (e) {
      debugPrint('[FCM] Desregistro fallido: $e');
    } finally {
      await _persistence.markPending(userId);
    }
  }

  /// Desactiva la cuenta [userId] en este dispositivo sin desregistrar el
  /// token ni tocar la bandera de registro persistida -- a diferencia de
  /// [unregister], el dispositivo sigue registrado para otras cuentas
  /// guardadas ahí. Pensado para "cambiar de cuenta sin cerrar sesión"
  /// ([switchAccount] en logout_helper.dart): la próxima vez que esta
  /// cuenta vuelva a loguearse en este dispositivo, [forceRegister] la
  /// reactiva. Nunca lanza excepciones al caller.
  Future<void> deactivateOnThisDevice(int userId) async {
    try {
      final deviceId = await _deviceIdProvider.getDeviceId();
      await _registrar.deactivateCurrentAccount(deviceId);
      debugPrint('[FCM] Cuenta $userId desactivada en este dispositivo');
    } catch (e) {
      debugPrint('[FCM] Desactivación por cambio de cuenta fallida: $e');
    }
  }
}
