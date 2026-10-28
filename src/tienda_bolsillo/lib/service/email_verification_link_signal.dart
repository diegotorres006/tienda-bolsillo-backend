import 'package:flutter/foundation.dart';

/// Canal para que [DeepLinkService] (fuera del árbol de widgets, escucha el
/// stream de `app_links` a nivel de app) le pase el código extraído de un
/// link `tiendabolsillo://verify?code=...` al diálogo OTP que esté escuchando.
///
/// Solo autocompleta las cajitas del código -- nunca envía la verificación
/// por sí solo, eso lo sigue disparando el usuario al tocar "Verificar".
class EmailVerificationLinkSignal extends ChangeNotifier {
  String? _pendingCode;

  String? get pendingCode => _pendingCode;

  void publish(String code) {
    _pendingCode = code;
    notifyListeners();
  }

  /// El diálogo OTP la llama tras consumir el código, para no reaplicarlo
  /// si el widget se reconstruye.
  void consume() {
    _pendingCode = null;
  }
}
