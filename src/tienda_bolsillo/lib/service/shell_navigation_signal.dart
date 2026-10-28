import 'package:flutter/widgets.dart';

/// Índices de las tabs de `ClienteShellScreen`.
abstract final class ClienteTab {
  static const int inicio = 0;
  static const int pide = 1;
  static const int paga = 2;
  static const int recibe = 3;
  static const int count = 4;
}

/// Índices de las tabs de `ProviderLayout`.
abstract final class ProviderTab {
  static const int home = 0;
  static const int misOfertas = 1;
  static const int cobros = 2;
  static const int entregas = 3;
  static const int count = 4;
}

/// A cuál de los dos shells va dirigida una solicitud. Existe porque ambos
/// escuchan la misma señal y sus índices de tab significan cosas distintas:
/// sin esto, un `2` para el cliente ("Paga") movería al proveedor a "Cobra".
enum ShellAudience { cliente, proveedor }

class ShellNavigationRequest {
  final ShellAudience audience;
  final int tab;

  /// Pantalla de detalle a abrir *dentro* del Navigator de [tab]. `null`
  /// deja la tab en su raíz.
  final WidgetBuilder? screen;

  const ShellNavigationRequest({
    required this.audience,
    required this.tab,
    this.screen,
  });
}

/// Canal único para pedirle a un shell que se pare en una tab concreta, y
/// opcionalmente que abra una pantalla de detalle dentro de esa tab.
///
/// Reemplaza al `navigatorKey.currentState.push(...)` que usaban los handlers
/// de notificaciones. Ese push montaba la pantalla en el Navigator **raíz**,
/// por encima del shell, con tres consecuencias: se construía con
/// `isEmbedded: false` (otro layout que el de la tab), tapaba la barra de
/// navegación inferior, y dejaba viva una segunda instancia de una pantalla
/// que ya existía dentro del `IndexedStack`.
///
/// También lo usan pantallas que viven fuera del Navigator de su tab y
/// necesitan devolver al usuario a otra (p. ej. `EntregaDetalleScreen` tras
/// validar un comprobante).
class ShellNavigationSignal extends ChangeNotifier {
  ShellNavigationRequest? _pending;

  ShellNavigationRequest? get pending => _pending;

  void go(ShellAudience audience, int tab, {WidgetBuilder? screen}) {
    _pending = ShellNavigationRequest(
      audience: audience,
      tab: tab,
      screen: screen,
    );
    notifyListeners();
  }

  /// Consume la solicitud para que no se vuelva a aplicar en el próximo build.
  void consume() => _pending = null;
}
