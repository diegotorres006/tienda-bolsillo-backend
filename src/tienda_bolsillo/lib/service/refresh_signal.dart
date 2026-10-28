import 'package:flutter/foundation.dart';

/// Notifica "algo cambió, recarga" ante eventos FCM — no guarda datos.
/// Abstracta: cada dominio necesita un tipo propio (subclases abajo) porque
/// `Provider` resuelve por tipo, y varias instancias del mismo tipo dejarían
/// solo la última alcanzable vía `context.read<T>()`.
abstract class RefreshSignal extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// NEW_OFFER / OFFER_UPDATED — pantalla de ofertas del cliente ("Pagos").
class OfertasRefreshSignal extends RefreshSignal {}

/// Eventos de estado de entrega — [EntregasScreen] (cliente y proveedor).
class EntregasRefreshSignal extends RefreshSignal {}

/// NEW_PAYMENT_VOUCHER — pantalla de Cobros del proveedor.
class PagosRefreshSignal extends RefreshSignal {}

/// CHAT_MESSAGE — pantalla de lista de chats (ChatListScreen).
class ChatRefreshSignal extends RefreshSignal {}
