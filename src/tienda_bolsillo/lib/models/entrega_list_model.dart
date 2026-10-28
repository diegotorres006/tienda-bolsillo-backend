import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';

enum EntregaActor {
  cliente('cliente'),
  proveedor('proveedor');

  final String value;
  const EntregaActor(this.value);
}

class CounterpartSummary {
  final int id;
  final String tipo;
  final String nombre;

  const CounterpartSummary({
    required this.id,
    required this.tipo,
    required this.nombre,
  });

  factory CounterpartSummary.fromJson(Map<String, dynamic> json) {
    return CounterpartSummary(
      id: _parseInt(json['id']),
      tipo: json['tipo'] as String? ?? '',
      nombre: json['nombre'] as String? ?? '',
    );
  }
}

class EntregaListPaymentInfo {
  final EstadoTransaccion estado;
  final double montoTotal;
  final String metodoPago;

  const EntregaListPaymentInfo({
    required this.estado,
    required this.montoTotal,
    required this.metodoPago,
  });

  /// Igual criterio que `TransaccionResponse.esPagoLocal`.
  bool get esPagoLocal => metodoPago == 'CONTRAENTREGA';

  factory EntregaListPaymentInfo.fromJson(Map<String, dynamic> json) {
    return EntregaListPaymentInfo(
      estado: EstadoTransaccion.fromString(json['estado'] as String? ?? ''),
      montoTotal: _parseDouble(json['monto_total']),
      metodoPago: json['metodo_pago'] as String? ?? 'TRANSFERENCIA',
    );
  }
}

class EntregaListDeliveryInfo {
  final DeliveryType deliveryType;
  final DeliveryStatus estadoEntrega;
  final String? codigoSeguimiento;

  /// Código que el cliente muestra a quien entrega el pedido, disponible
  /// también en el listado para no tener que entrar al detalle.
  final String? codigoConfirmacion;

  const EntregaListDeliveryInfo({
    required this.deliveryType,
    required this.estadoEntrega,
    this.codigoSeguimiento,
    this.codigoConfirmacion,
  });

  factory EntregaListDeliveryInfo.fromJson(Map<String, dynamic> json) {
    return EntregaListDeliveryInfo(
      deliveryType: DeliveryTypeExtension.fromDatabaseValue(
        json['metodo_entrega'] as String? ?? 'EN_LOCAL',
      ),
      estadoEntrega: DeliveryStatusExtension.fromDatabaseValue(
        json['estado_entrega'] as String? ?? 'PENDIENTE_PREPARACION',
      ),
      codigoSeguimiento: json['codigo_seguimiento'] as String?,
      codigoConfirmacion: json['codigo_confirmacion'] as String?,
    );
  }

  EntregaListDeliveryInfo copyWith({DeliveryStatus? estadoEntrega}) {
    return EntregaListDeliveryInfo(
      deliveryType: deliveryType,
      estadoEntrega: estadoEntrega ?? this.estadoEntrega,
      codigoSeguimiento: codigoSeguimiento,
      codigoConfirmacion: codigoConfirmacion,
    );
  }
}

class EntregaListItem {
  final int entregaId;
  final int transaccionId;
  final int? ordenId;
  final String titulo;
  final String descripcion;
  final DateTime? solicitudCreatedAt;
  final CounterpartSummary counterpart;
  final EntregaListPaymentInfo payment;
  final EntregaListDeliveryInfo delivery;
  final DateTime? sortAt;
  final DateTime? updatedAt;

  /// True si el usuario ya calificó la contraparte.
  final bool calificada;

  const EntregaListItem({
    required this.entregaId,
    required this.transaccionId,
    this.ordenId,
    required this.titulo,
    this.descripcion = '',
    this.solicitudCreatedAt,
    required this.counterpart,
    required this.payment,
    required this.delivery,
    this.sortAt,
    this.updatedAt,
    this.calificada = false,
  });

  factory EntregaListItem.fromJson(Map<String, dynamic> json) {
    final counterpartJson = json['counterpart'];
    final paymentJson = json['payment'];
    final deliveryJson = json['delivery'];

    return EntregaListItem(
      entregaId: _parseInt(json['entrega_id']),
      transaccionId: _parseInt(json['transaccion_id']),
      ordenId: _parseNullableInt(json['orden_id']),
      titulo: json['titulo'] as String? ?? '',
      descripcion: json['descripcion'] as String? ?? '',
      solicitudCreatedAt: _parseDateTime(json['solicitud_created_at']),
      counterpart: CounterpartSummary.fromJson(
        Map<String, dynamic>.from(
          counterpartJson is Map ? counterpartJson : const <String, dynamic>{},
        ),
      ),
      payment: EntregaListPaymentInfo.fromJson(
        Map<String, dynamic>.from(
          paymentJson is Map ? paymentJson : const <String, dynamic>{},
        ),
      ),
      delivery: EntregaListDeliveryInfo.fromJson(
        Map<String, dynamic>.from(
          deliveryJson is Map ? deliveryJson : const <String, dynamic>{},
        ),
      ),
      sortAt: _parseDateTime(json['sort_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      calificada: json['calificada'] as bool? ?? false,
    );
  }

  EntregaListItem copyWith({
    EntregaListDeliveryInfo? delivery,
    DateTime? sortAt,
    DateTime? updatedAt,
    bool? calificada,
  }) {
    return EntregaListItem(
      entregaId: entregaId,
      transaccionId: transaccionId,
      ordenId: ordenId,
      titulo: titulo,
      descripcion: descripcion,
      solicitudCreatedAt: solicitudCreatedAt,
      counterpart: counterpart,
      payment: payment,
      delivery: delivery ?? this.delivery,
      sortAt: sortAt ?? this.sortAt,
      updatedAt: updatedAt ?? this.updatedAt,
      calificada: calificada ?? this.calificada,
    );
  }
}

class PaginatedEntregaListResponse {
  final List<EntregaListItem> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  const PaginatedEntregaListResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  factory PaginatedEntregaListResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List? ?? const [];
    return PaginatedEntregaListResponse(
      items: rawItems
          .map(
            (item) => EntregaListItem.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
      page: _parseInt(json['page']),
      limit: _parseInt(json['limit']),
      total: _parseInt(json['total']),
      totalPages: _parseInt(json['total_pages']),
    );
  }
}

int _parseInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

int? _parseNullableInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double _parseDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}

DateTime? _parseDateTime(dynamic value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value);
}
