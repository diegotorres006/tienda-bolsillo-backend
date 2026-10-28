/// Catálogo centralizado de mensajes de error para el usuario.
///
/// Organizado en 5 categorías:
///   - Red         : sin conexión o timeout
///   - Sesión      : token expirado o acceso denegado
///   - Validación  : datos inválidos o regla de negocio rechazada
///   - Servidor    : error 5xx o servicio caído
///   - Inesperado  : fallback para cualquier otro caso
///
/// Uso en catch genérico:
///   } catch (e) {
///     _errorMessage = AppErrorMessages.fromException(e);
///   }
library;

class AppErrorMessages {
  // ── Red ─────────────────────────────────────────────────────────────────────
  static const String networkError =
      'Sin conexión. Verifica tu red e inténtalo de nuevo.';

  static const String timeoutError =
      'La conexión tardó demasiado. Verifica tu red e inténtalo de nuevo.';

  // ── Sesión / Autenticación ───────────────────────────────────────────────────
  static const String sessionExpired =
      'Tu sesión ha expirado. Vuelve a iniciar sesión.';

  static const String accessDenied =
      'No tienes permiso para realizar esta acción.';

  // ── Servidor ─────────────────────────────────────────────────────────────────
  static const String serverUnavailable =
      'El servicio no está disponible en este momento. Inténtalo más tarde.';

  // ── Inesperado (fallback) ────────────────────────────────────────────────────
  static const String unexpectedError =
      'Ocurrió un error inesperado. Si el problema persiste, contacta al soporte.';

  /// Devuelve el mensaje amigable para cualquier excepción.
  ///
  /// Orden de resolución:
  /// 1. Excepciones de dominio de la app → usan su propio .toString() (siempre amigable).
  /// 2. Exception lanzada explícitamente en código de la app → extrae el mensaje
  ///    quitando el prefijo "Exception: " que agrega Dart.
  /// 3. Cualquier otro tipo (Error, excepción de librería no controlada) → [unexpectedError].
  static String fromException(Object e) {
    // 1. Excepciones de dominio: toString() devuelve .message amigable.
    const domainTypes = {
      'AuthException',
      'SolicitudException',
      'OfertaException',
      'EntregaException',
      'ClienteException',
      'ProveedorException',
      'CuentaException',
      'SignupException',
      'ImageException',
      'CalificacionException',
      'TransaccionException',
      'ClientAddressException',
      'ProviderAddressException',
      'IdentityUpdateException',
      'FcmException',
    };

    if (domainTypes.contains(e.runtimeType.toString())) {
      final msg = e.toString();
      return msg.isNotEmpty ? msg : unexpectedError;
    }

    // 2. Exception genérica lanzada desde código de la app con mensaje amigable.
    //    Dart antepone "Exception: " al toString() de Exception(), lo quitamos.
    if (e is Exception) {
      final raw = e.toString();
      final msg = raw.startsWith('Exception: ')
          ? raw.substring('Exception: '.length)
          : raw;
      if (msg.isNotEmpty) return msg;
    }

    // 3. Fallback para errores de librería o errores de programación.
    return unexpectedError;
  }
}
