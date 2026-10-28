import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';

/// Cuenta pedidos disponibles para el proveedor (badge de "Pide") con
/// polling periódico, además de refrescar bajo demanda vía [refresh].
///
/// El período de este poller (127s) está desincronizado a propósito del de
/// [PagosTrackerController] (133s) y [DeliveryTrackerController] (121s):
/// los tres arrancan juntos en `initState`, y si compartieran el mismo
/// período de 2 min quedarían sincronizados para siempre, disparando sus
/// tres `refresh()` en el mismo instante y amplificando cualquier bache de
/// red en vez de repartir la carga.
class SolicitudesTrackerController extends ChangeNotifier {
  final SolicitudService _service = SolicitudService();
  final SessionService _session = SessionService();

  int _pendingCount = 0;
  Timer? _timer;
  Timer? _initialDelayTimer;
  bool _disposed = false;

  int get pendingCount => _pendingCount;
  bool get hasPending => _pendingCount > 0;

  void startTracking() {
    if (_timer != null) return;
    _initialDelayTimer = Timer(const Duration(seconds: 3), () {
      _initialDelayTimer = null;
      refresh();
    });
    // 127s en vez de 120s -- desincroniza a propósito este poller del de
    // Pagos/Delivery (mismo patrón, mismo período de 2min): si los tres
    // arrancan juntos en initState y comparten período exacto, quedan
    // sincronizados para siempre y disparan sus 3 refresh() en el mismo
    // instante cada vez, lo que amplifica cualquier bache de red en vez de
    // repartir la carga.
    _timer = Timer.periodic(const Duration(seconds: 127), (_) => refresh());
  }

  void stopTracking() {
    _initialDelayTimer?.cancel();
    _initialDelayTimer = null;
    _timer?.cancel();
    _timer = null;
    _pendingCount = 0;
  }

  Future<void> refresh() async {
    // Cubre tanto la llamada directa (listener no removido a tiempo) como
    // la reanudación de un await posterior a dispose() -- notifyListeners()
    // sobre un ChangeNotifier disposed explota en ambos casos.
    if (_disposed) return;
    if (!_session.isProveedor || !_session.isAuthenticated) {
      if (_pendingCount != 0) {
        _pendingCount = 0;
        notifyListeners();
      }
      return;
    }
    try {
      // limit:1 — solo necesitamos el campo `total`, no los ítems
      final result = await _service
          .getAvailableRequests(page: 1, limit: 1)
          .timeout(const Duration(seconds: 10));
      if (_disposed) return;
      final count = result.total;
      if (_pendingCount != count) {
        _pendingCount = count;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[SolicitudesTrackerController] error: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stopTracking();
    _service.dispose();
    super.dispose();
  }
}
