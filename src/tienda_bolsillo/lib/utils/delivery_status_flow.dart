import 'package:tienda_bolsillo/models/delivery_model.dart';

class DeliveryStatusFlow {
  const DeliveryStatusFlow._();

  /// Estados ordenados para el timeline (Store: inPrep→readyForPickup→
  /// completed; Home: inPrep→inTransit→completed); legado antepone pendingPreparation.
  static List<DeliveryStatus> timelineStatusesForDisplay(
    DeliveryType deliveryType,
    DeliveryStatus status,
  ) {
    const storeOrder = [
      DeliveryStatus.inPreparation,
      DeliveryStatus.readyForPickup,
      DeliveryStatus.completed,
    ];
    const homeOrder = [
      DeliveryStatus.inPreparation,
      DeliveryStatus.inTransit,
      DeliveryStatus.completed,
    ];
    final order = deliveryType == DeliveryType.store ? storeOrder : homeOrder;
    if (status == DeliveryStatus.pendingPreparation) {
      return [DeliveryStatus.pendingPreparation, ...order];
    }
    return List.from(order);
  }

  /// True si el estado está "atrás" en la progresión y no se puede volver.
  static bool isStatusBlocked(DeliveryStatus status, DeliveryModel entrega) {
    final current = entrega.status;
    // Si está en incident o cancelado, no hay opciones disponibles (no bloqueamos)
    if (current == DeliveryStatus.incident ||
        current == DeliveryStatus.cancelled) {
      return false;
    }
    final order = timelineStatusesForDisplay(entrega.deliveryType, current);
    final currentIdx = order.indexOf(current);
    final statusIdx = order.indexOf(status);
    if (currentIdx < 0 || statusIdx < 0) return false;
    return statusIdx < currentIdx;
  }

  /// Estados a los que el proveedor puede avanzar. No incluye cancelado ni
  /// incidencia. Recibe `deliveryType`/`status` sueltos para reutilizarse
  /// desde la lista de entregas.
  static List<DeliveryStatus> availableProviderStatuses(
    DeliveryType deliveryType,
    DeliveryStatus status,
  ) {
    switch (status) {
      case DeliveryStatus.pendingPreparation:
        return const [DeliveryStatus.inPreparation];
      case DeliveryStatus.inPreparation:
        if (deliveryType == DeliveryType.store) {
          return const [DeliveryStatus.readyForPickup];
        }
        return const [DeliveryStatus.inTransit];
      case DeliveryStatus.readyForPickup:
      case DeliveryStatus.inTransit:
      case DeliveryStatus.delivered:
      case DeliveryStatus.disputed:
        return const [];
      case DeliveryStatus.incident:
        if (deliveryType == DeliveryType.store) {
          return const [
            DeliveryStatus.inPreparation,
            DeliveryStatus.readyForPickup,
          ];
        }
        return const [DeliveryStatus.inPreparation, DeliveryStatus.inTransit];
      case DeliveryStatus.completed:
      case DeliveryStatus.cancelled:
        return const [];
    }
  }

  /// Refleja `_allowed_provider_transitions` del backend: desde estos
  /// estados el proveedor puede reportar una incidencia.
  static bool canReportIncident(DeliveryStatus status) {
    return status == DeliveryStatus.inPreparation ||
        status == DeliveryStatus.readyForPickup ||
        status == DeliveryStatus.inTransit;
  }

  /// Refleja `_allowed_provider_transitions` del backend: `readyForPickup`/
  /// `inTransit` no pueden cancelarse directo, hay que pasar por `incident`.
  static bool canCancel(DeliveryStatus status) {
    return status == DeliveryStatus.pendingPreparation ||
        status == DeliveryStatus.inPreparation ||
        status == DeliveryStatus.incident;
  }

  static String modeLabel(DeliveryModel entrega) {
    return entrega.deliveryType == DeliveryType.store
        ? 'Retiro en el local'
        : 'Envío a domicilio';
  }

  /// Etiqueta del botón de acción rápida que lleva a `target`. Compartida
  /// entre la lista de Entregas y el detalle.
  static String quickActionLabel(DeliveryStatus target) {
    switch (target) {
      case DeliveryStatus.inPreparation:
        return 'Preparar';
      case DeliveryStatus.readyForPickup:
        return 'Listo';
      case DeliveryStatus.inTransit:
        return 'Despachar';
      default:
        return 'Actualizar';
    }
  }

  /// Etiqueta contextual según el tipo de entrega (store: "Listo para
  /// retirar"/"Retirado por cliente"; delivery: "En camino"/"Entregado").
  static String statusLabel(DeliveryStatus status, DeliveryType deliveryType) {
    final isStore = deliveryType == DeliveryType.store;
    return switch (status) {
      DeliveryStatus.pendingPreparation => 'Pendiente de preparación',
      DeliveryStatus.inPreparation => 'En preparación',
      DeliveryStatus.readyForPickup =>
        isStore ? 'Listo para retirar' : 'Listo para entrega',
      DeliveryStatus.inTransit => 'En camino',
      DeliveryStatus.delivered =>
        isStore ? 'Retirado por cliente' : 'Entregado',
      DeliveryStatus.disputed => 'Con reclamo',
      DeliveryStatus.completed => 'Pedido cerrado',
      DeliveryStatus.incident => 'Incidencia',
      DeliveryStatus.cancelled => 'Cancelado',
    };
  }
}
