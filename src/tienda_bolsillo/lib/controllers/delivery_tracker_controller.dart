import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/models/entrega_list_model.dart';
import 'package:tienda_bolsillo/service/entrega_service.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';

/// Cuenta entregas del proveedor esperando preparación/despacho (badge de
/// "Entrega") con polling periódico, además de refrescar bajo demanda vía
/// [refresh].
///
/// El período de este poller (121s) está desincronizado a propósito del de
/// [SolicitudesTrackerController] (127s) y [PagosTrackerController] (133s)
/// -- ver ese archivo para la razón completa: evitar que los tres pollers,
/// arrancados juntos en `initState`, queden sincronizados en un mismo
/// período de 2 min y disparen sus `refresh()` al mismo tiempo.
class DeliveryTrackerController extends ChangeNotifier {
  final EntregaService _entregaService = EntregaService();
  final SessionService _sessionService = SessionService();

  // Cota razonable para el badge: un proveedor con más de esta cantidad de
  // entregas simultáneas esperando preparación/despacho es un caso extremo
  // (mismo límite que ya acepta la home del proveedor en entregas_screen.dart).
  static const int _pendingCheckLimit = 100;

  int _pendingCount = 0;
  Timer? _pollingTimer;
  Timer? _initialDelayTimer;
  bool _disposed = false;

  int get pendingCount => _pendingCount;
  bool get hasPendingDeliveries => _pendingCount > 0;

  DeliveryTrackerController();

  void startTracking() {
    if (_pollingTimer != null) return;

    _initialDelayTimer = Timer(const Duration(seconds: 2), () {
      _initialDelayTimer = null;
      refresh();
    });

    // 121s en vez de 120s -- desincroniza a propósito este poller del de
    // Solicitudes/Pagos (mismo patrón, mismo período de 2min): si los tres
    // arrancan juntos en initState y comparten período exacto, quedan
    // sincronizados para siempre y disparan sus 3 refresh() en el mismo
    // instante cada vez, lo que amplifica cualquier bache de red en vez de
    // repartir la carga.
    _pollingTimer = Timer.periodic(const Duration(seconds: 121), (_) {
      refresh();
    });
  }

  void stopTracking() {
    _initialDelayTimer?.cancel();
    _initialDelayTimer = null;
    _pollingTimer?.cancel();
    _pollingTimer = null;
    _pendingCount = 0;
  }

  Future<void> refresh() async {
    await _checkPendingDeliveries();
  }

  Future<void> _checkPendingDeliveries() async {
    // Cubre tanto la llamada directa (listener no removido a tiempo) como
    // la reanudación de un await posterior a dispose() -- notifyListeners()
    // sobre un ChangeNotifier disposed explota en ambos casos.
    if (_disposed) return;
    if (!_sessionService.isProveedor || !_sessionService.isAuthenticated) {
      if (_pendingCount != 0) {
        _pendingCount = 0;
        notifyListeners();
      }
      return;
    }

    try {
      // soloActivas filtra en servidor lo que ya no está completado ni
      // cancelado. El badge debe mantenerse mientras la entrega siga
      // activa (incluye readyForPickup/inTransit/incident), y solo bajar
      // cuando el cliente confirme la recepción (estado completed).
      final result = await _entregaService
          .getMisEntregas(
            actor: EntregaActor.proveedor,
            page: 1,
            limit: _pendingCheckLimit,
            soloActivas: true,
          )
          .timeout(const Duration(seconds: 10));

      if (_disposed) return;
      final count = result.items.length;
      if (_pendingCount != count) {
        _pendingCount = count;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error tracking deliveries: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stopTracking();
    _entregaService.dispose();
    super.dispose();
  }
}
