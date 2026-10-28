import 'package:flutter/foundation.dart';

String getPlatform() {
  if (kIsWeb) {
    return 'web';
  }

  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.iOS:
      return 'ios';
    case TargetPlatform.macOS:
      return 'macos';
    case TargetPlatform.windows:
      return 'windows';
    case TargetPlatform.linux:
      throw UnsupportedError(
        'GetPlatform: Linux no está soportado para el registro de tokens FCM.',
      );
    default:
      throw UnsupportedError(
        'GetPlatform: Plataforma no reconocida (${defaultTargetPlatform.name}).',
      );
  }
}

/// true solo en la app nativa de iOS (no en Safari/web sobre iPhone).
/// En iOS se oculta todo lo relacionado con planes/suscripciones del negocio
/// (App Store guidelines 3.1.1/3.1.3): la suscripción se gestiona fuera de
/// la app y no se puede comprar ni mencionar dentro de ella.
bool get isIOSApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
