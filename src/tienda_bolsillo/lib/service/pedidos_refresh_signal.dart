import 'package:flutter/foundation.dart';

/// Señal global que se dispara cuando llega un evento FCM relevante para la
/// pantalla de pedidos del proveedor (NEW_REQUEST, REQUEST_UPDATED,
/// OFFER_ACCEPTED), para que la pantalla se refresque desde la API sin
/// esperar una acción manual del usuario (pull-to-refresh).
///
/// No reemplaza a [NotificationService]: no guarda los pedidos en memoria,
/// solo notifica que "algo cambió" — quien escucha decide cómo recargar.
class PedidosRefreshSignal extends ChangeNotifier {
  void notify() => notifyListeners();
}
