import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kOfertasPendingKey = 'nav_badge_ofertas_pending';
const String _kEntregasPendingKey = 'nav_badge_entregas_pending';
const String _kOfertasSeenKey = 'nav_badge_ofertas_seen';
const String _kEntregasLastStateKey = 'nav_badge_entregas_last_state';

/// Señal global de badges de navegación del cliente.
///
/// Tiene dos fuentes que se complementan:
/// - Eventos FCM recibidos en foreground (ver `_handleForegroundMessage` en
///   inicializar_app_notificaciones.dart) marcan el badge en tiempo real.
/// - `reconcileOfertas`/`reconcileEntregas`, llamados al abrir/reanudar la
///   app (ver `ClienteShellScreen`), comparan contra el backend para cubrir
///   los casos en que no llegó o no se recibió el push en foreground.
///
/// Las ofertas se identifican por (solicitudId, ofertaId): un ID nuevo es
/// siempre una oferta distinta, así que una vez vista queda marcada como
/// vista para siempre.
///
/// Las entregas/transacciones son distintas: el mismo transacciónId puede
/// necesitar atención más de una vez (ej. comprobante validado y, más
/// adelante, el estado de envío cambia de nuevo). Por eso no se recuerda
/// solo si ya se vio, sino el último estado (pago + envío) con el que se
/// vio, y se vuelve a marcar si ese estado cambió desde la última revisión.
class NavBadgeSignal extends ChangeNotifier {
  Set<String> _ofertasPending = {};
  Set<String> _entregasPending = {};
  Set<String> _ofertasSeen = {};
  Map<String, String> _entregasLastState = {};

  int get ofertasPendingCount => _ofertasPending.length;
  int get entregasPendingCount => _entregasPending.length;

  /// Badge de "Pide": cuántos de MIS pedidos tienen al menos una oferta
  /// nueva sin ver -- derivado de `_ofertasPending` (mismo dato que ya
  /// alimenta "Paga", solo contado por solicitud en vez de por oferta), sin
  /// estado ni persistencia propia.
  int get pedidosPendingCount =>
      _ofertasPending.map((key) => key.split(':').first).toSet().length;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _ofertasPending = (prefs.getStringList(_kOfertasPendingKey) ?? []).toSet();
    _entregasPending = (prefs.getStringList(_kEntregasPendingKey) ?? [])
        .toSet();
    _ofertasSeen = (prefs.getStringList(_kOfertasSeenKey) ?? []).toSet();
    _entregasLastState = _decodeStateMap(
      prefs.getString(_kEntregasLastStateKey),
    );
    notifyListeners();
  }

  Future<void> markOferta(int solicitudId, int ofertaId) async {
    final key = '$solicitudId:$ofertaId';
    if (_ofertasSeen.contains(key)) return;
    if (_ofertasPending.add(key)) {
      notifyListeners();
      await _persist(_kOfertasPendingKey, _ofertasPending);
    }
  }

  Future<void> clearOferta(int solicitudId, int ofertaId) async {
    final key = '$solicitudId:$ofertaId';
    final removed = _ofertasPending.remove(key);
    if (removed) {
      notifyListeners();
      await _persist(_kOfertasPendingKey, _ofertasPending);
    }
    if (_ofertasSeen.add(key)) {
      await _persist(_kOfertasSeenKey, _ofertasSeen);
    }
  }

  /// Marca la tab "Entrega" como pendiente. A diferencia de las ofertas,
  /// un evento en tiempo real siempre marca sin importar si ese
  /// `transaccionId` ya se había revisado antes — puede tratarse de un
  /// cambio nuevo sobre algo que el cliente ya vio.
  Future<void> markEntrega(int transaccionId) async {
    final key = '$transaccionId';
    if (_entregasPending.add(key)) {
      notifyListeners();
      await _persist(_kEntregasPendingKey, _entregasPending);
    }
  }

  /// Limpia el badge de una entrega/transacción. Si se provee
  /// [currentState] (recomendado: combinar estado de pago + estado de
  /// envío), se recuerda como el último estado revisado, para que la
  /// reconciliación solo la vuelva a marcar si ese estado cambia después.
  Future<void> clearEntrega(int transaccionId, {String? currentState}) async {
    final key = '$transaccionId';
    final removed = _entregasPending.remove(key);
    if (removed) {
      notifyListeners();
      await _persist(_kEntregasPendingKey, _entregasPending);
    }
    if (currentState != null && _entregasLastState[key] != currentState) {
      _entregasLastState[key] = currentState;
      await _persistStateMap();
    }
  }

  /// Reconcilia contra la lista real de ofertas recibidas (solicitudId,
  /// ofertaId) traída del backend: marca como pendiente cualquiera que el
  /// cliente todavía no haya abierto en detalle, y quita cualquier ID que
  /// haya quedado marcado como pendiente (ej. por un push) pero que ya no
  /// aparece en la lista vigente del backend — evita que el aviso se quede
  /// pegado para siempre si el cliente nunca abrió el detalle.
  Future<void> reconcileOfertas(
    List<({int solicitudId, int ofertaId})> ofertas,
  ) async {
    var changed = false;
    final currentKeys = ofertas
        .map((o) => '${o.solicitudId}:${o.ofertaId}')
        .toSet();
    for (final o in ofertas) {
      final key = '${o.solicitudId}:${o.ofertaId}';
      if (!_ofertasSeen.contains(key) && _ofertasPending.add(key)) {
        changed = true;
      }
    }
    final before = _ofertasPending.length;
    _ofertasPending.retainWhere(currentKeys.contains);
    if (_ofertasPending.length != before) changed = true;
    if (changed) {
      notifyListeners();
      await _persist(_kOfertasPendingKey, _ofertasPending);
    }
  }

  /// Reconcilia contra el estado real de las entregas activas del
  /// cliente: marca como pendiente cualquier transacción que nunca se
  /// haya visto, o cuyo estado (pago + envío) cambió desde la última vez
  /// que el cliente la revisó en detalle; y quita cualquier transacción
  /// que ya no está en la lista de entregas activas (se completó o
  /// canceló) pero seguía marcada como pendiente localmente.
  Future<void> reconcileEntregas(
    List<({int transaccionId, String state})> items,
  ) async {
    var changed = false;
    final currentKeys = items.map((i) => '${i.transaccionId}').toSet();
    for (final item in items) {
      final key = '${item.transaccionId}';
      if (_entregasLastState[key] != item.state && _entregasPending.add(key)) {
        changed = true;
      }
    }
    final before = _entregasPending.length;
    _entregasPending.retainWhere(currentKeys.contains);
    if (_entregasPending.length != before) changed = true;
    if (changed) {
      notifyListeners();
      await _persist(_kEntregasPendingKey, _entregasPending);
    }
  }

  Future<void> _persist(String key, Set<String> value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, value.toList());
  }

  Future<void> _persistStateMap() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kEntregasLastStateKey,
      jsonEncode(_entregasLastState),
    );
  }

  Map<String, String> _decodeStateMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((key, value) => MapEntry(key, value as String));
    } catch (_) {
      return {};
    }
  }
}
