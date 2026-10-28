import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';

import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/service/email_verification_link_signal.dart';

/// Escucha links `tiendabolsillo://verify?code=XXXXXX` (el botón opcional
/// del correo de verificación) y publica el código en
/// [EmailVerificationLinkSignal] para que el diálogo OTP lo autocomplete.
/// También escucha `tiendabolsillo://activar-sucursal?token=XXXX`, que en
/// vez de publicar una señal navega directo -- quien lo abre no tiene
/// sesión ni una pantalla específica ya esperándolo.
///
/// Se inicializa una única vez en `app_bootstrap.dart::buildApp()` -- tanto
/// `getInitialLink()` (cold start: la app estaba cerrada y el link la abrió)
/// como `uriLinkStream` (la app ya estaba corriendo) alimentan la misma
/// señal.
class DeepLinkService {
  static StreamSubscription<Uri>? _subscription;

  static Future<void> init(EmailVerificationLinkSignal signal) async {
    final appLinks = AppLinks();

    try {
      final initialUri = await appLinks.getInitialLink();
      if (initialUri != null) _handle(initialUri, signal);
    } catch (e) {
      debugPrint('[DeepLinkService] getInitialLink error: $e');
    }

    _subscription?.cancel();
    _subscription = appLinks.uriLinkStream.listen(
      (uri) => _handle(uri, signal),
      onError: (e) => debugPrint('[DeepLinkService] uriLinkStream error: $e'),
    );
  }

  static void _handle(Uri uri, EmailVerificationLinkSignal signal) {
    if (uri.scheme != 'tiendabolsillo') return;

    if (uri.host == 'verify') {
      final code = uri.queryParameters['code'];
      if (code == null || code.isEmpty) return;
      signal.publish(code);
      return;
    }

    if (uri.host == 'activar-sucursal') {
      final token = uri.queryParameters['token'];
      if (token == null || token.isEmpty) return;
      _navigateToActivation(token);
      return;
    }
  }

  /// En cold start, `_handle` corre antes de que `runApp()` monte el
  /// Navigator (`DeepLinkService.init()` se llama dentro de `buildApp()`,
  /// antes de construir el `MaterialApp`), así que `navigatorKey.currentState`
  /// todavía es null en ese momento -- un `pushNamed` directo se perdería en
  /// silencio. Si ya hay Navigator (link recibido con la app corriendo) se
  /// navega de una; si no, se difiere al primer frame renderizado.
  static void _navigateToActivation(String token) {
    final navigator = navigatorKey.currentState;
    if (navigator != null) {
      navigator.pushNamed(AppRoutes.activarSucursal, arguments: token);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigatorKey.currentState?.pushNamed(
        AppRoutes.activarSucursal,
        arguments: token,
      );
    });
  }
}
