class DeliveryModel {
  final int? id;
  final int? transaccionId;
  final DeliveryType deliveryType;
  final DeliveryMethod? deliveryMethod;
  final DeliveryStatus status;
  final String? recipientName;
  final String? recipientPhone;
  final double? deliveryCost;
  final Map<String, dynamic>? deliveryAddress;
  final String? trackingCode;
  final String? confirmationCode;
  final String? notes;
  final DateTime? readyDate;
  final DateTime? dispatchDate;
  final DateTime? deliveryDate;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const DeliveryModel({
    this.id,
    this.transaccionId,
    required this.deliveryType,
    this.deliveryMethod,
    this.status = DeliveryStatus.pendingPreparation,
    this.recipientName,
    this.recipientPhone,
    this.deliveryCost,
    this.deliveryAddress,
    this.trackingCode,
    this.confirmationCode,
    this.notes,
    this.readyDate,
    this.dispatchDate,
    this.deliveryDate,
    this.createdAt,
    this.updatedAt,
  });

  factory DeliveryModel.fromJson(Map<String, dynamic> json) {
    return DeliveryModel(
      id: _parseInt(json['id']),
      transaccionId: _parseInt(json['transaccion_id']),
      deliveryType: DeliveryTypeExtension.fromDatabaseValue(
        json['metodo_entrega'] as String? ?? 'EN_LOCAL',
      ),
      deliveryMethod: json['metodo_entrega_detalle'] != null
          ? DeliveryMethodExtension.fromDatabaseValue(
              json['metodo_entrega_detalle'] as String,
            )
          : null,
      status: DeliveryStatusExtension.fromDatabaseValue(
        json['estado_entrega'] as String? ?? 'PENDIENTE_PREPARACION',
      ),
      recipientName: json['nombre_receptor'] as String?,
      recipientPhone: json['telefono_receptor'] as String?,
      deliveryCost: _parseDouble(json['costo_entrega']),
      deliveryAddress: json['direccion_entrega'] != null
          ? Map<String, dynamic>.from(json['direccion_entrega'] as Map)
          : null,
      trackingCode: json['codigo_seguimiento'] as String?,
      confirmationCode: json['codigo_confirmacion'] as String?,
      notes: json['observaciones'] as String?,
      readyDate: _parseDateTime(json['fecha_lista']),
      dispatchDate: _parseDateTime(json['fecha_despacho']),
      deliveryDate: _parseDateTime(json['fecha_entrega']),
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': id,
      if (transaccionId != null) 'transaccion_id': transaccionId,
      'metodo_entrega': deliveryType.toDatabaseValue,
      if (deliveryMethod != null)
        'metodo_entrega_detalle': deliveryMethod!.toDatabaseValue,
      'estado_entrega': status.toDatabaseValue,
      if (recipientName != null) 'nombre_receptor': recipientName,
      if (recipientPhone != null) 'telefono_receptor': recipientPhone,
      if (deliveryCost != null) 'costo_entrega': deliveryCost,
      if (deliveryAddress != null) 'direccion_entrega': deliveryAddress,
      if (trackingCode != null) 'codigo_seguimiento': trackingCode,
      if (confirmationCode != null) 'codigo_confirmacion': confirmationCode,
      if (notes != null) 'observaciones': notes,
      if (readyDate != null) 'fecha_lista': readyDate!.toIso8601String(),
      if (dispatchDate != null)
        'fecha_despacho': dispatchDate!.toIso8601String(),
      if (deliveryDate != null)
        'fecha_entrega': deliveryDate!.toIso8601String(),
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  DeliveryModel copyWith({
    int? id,
    int? transaccionId,
    DeliveryType? deliveryType,
    DeliveryMethod? deliveryMethod,
    DeliveryStatus? status,
    String? recipientName,
    String? recipientPhone,
    double? deliveryCost,
    Map<String, dynamic>? deliveryAddress,
    String? trackingCode,
    String? confirmationCode,
    String? notes,
    DateTime? readyDate,
    DateTime? dispatchDate,
    DateTime? deliveryDate,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DeliveryModel(
      id: id ?? this.id,
      transaccionId: transaccionId ?? this.transaccionId,
      deliveryType: deliveryType ?? this.deliveryType,
      deliveryMethod: deliveryMethod ?? this.deliveryMethod,
      status: status ?? this.status,
      recipientName: recipientName ?? this.recipientName,
      recipientPhone: recipientPhone ?? this.recipientPhone,
      deliveryCost: deliveryCost ?? this.deliveryCost,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      trackingCode: trackingCode ?? this.trackingCode,
      confirmationCode: confirmationCode ?? this.confirmationCode,
      notes: notes ?? this.notes,
      readyDate: readyDate ?? this.readyDate,
      dispatchDate: dispatchDate ?? this.dispatchDate,
      deliveryDate: deliveryDate ?? this.deliveryDate,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

enum DeliveryType { store, delivery }

extension DeliveryTypeExtension on DeliveryType {
  String get displayName {
    switch (this) {
      case DeliveryType.store:
        return 'Retiro en local';
      case DeliveryType.delivery:
        return 'Entrega a domicilio';
    }
  }

  String get toDatabaseValue {
    switch (this) {
      case DeliveryType.store:
        return 'EN_LOCAL';
      case DeliveryType.delivery:
        return 'PROPIO';
    }
  }

  static DeliveryType fromDatabaseValue(String value) {
    switch (value.toUpperCase()) {
      case 'COURIER':
      case 'PROPIO':
        return DeliveryType.delivery;
      case 'EN_LOCAL':
      default:
        return DeliveryType.store;
    }
  }
}

enum DeliveryMethod { pickBox, laarCourier }

extension DeliveryMethodExtension on DeliveryMethod {
  String get displayName {
    switch (this) {
      case DeliveryMethod.pickBox:
        return 'Pick Box';
      case DeliveryMethod.laarCourier:
        return 'LaarCourier';
    }
  }

  String get toDatabaseValue => 'COURIER';

  static DeliveryMethod? fromDatabaseValue(String value) {
    switch (value.toUpperCase()) {
      case 'COURIER':
        return DeliveryMethod.pickBox;
      default:
        return null;
    }
  }
}

enum DeliveryStatus {
  pendingPreparation,
  inPreparation,
  readyForPickup,
  inTransit,
  incident,

  /// Entregada y esperando el plazo de reclamo del cliente.
  delivered,

  /// El cliente reportó un problema: el cierre automático queda congelado.
  disputed,

  completed,
  cancelled,
}

extension DeliveryStatusExtension on DeliveryStatus {
  String get toDatabaseValue {
    switch (this) {
      case DeliveryStatus.pendingPreparation:
        return 'PENDIENTE_PREPARACION';
      case DeliveryStatus.inPreparation:
        return 'EN_PREPARACION';
      case DeliveryStatus.readyForPickup:
        return 'LISTO_PARA_RETIRO';
      case DeliveryStatus.inTransit:
        return 'EN_CAMINO';
      case DeliveryStatus.incident:
        return 'INCIDENCIA';
      case DeliveryStatus.delivered:
        return 'ENTREGADA';
      case DeliveryStatus.disputed:
        return 'EN_DISPUTA';
      case DeliveryStatus.completed:
        return 'COMPLETADA';
      case DeliveryStatus.cancelled:
        return 'CANCELADA';
    }
  }

  String get label {
    switch (this) {
      case DeliveryStatus.pendingPreparation:
        return 'Pendiente de preparación';
      case DeliveryStatus.inPreparation:
        return 'En preparación';
      case DeliveryStatus.readyForPickup:
        return 'Listo para entrega';
      case DeliveryStatus.inTransit:
        return 'En camino';
      case DeliveryStatus.incident:
        return 'Incidencia';
      case DeliveryStatus.delivered:
        return 'Entregada';
      case DeliveryStatus.disputed:
        return 'Con reclamo';
      case DeliveryStatus.completed:
        return 'Completada';
      case DeliveryStatus.cancelled:
        return 'Cancelada';
    }
  }

  static DeliveryStatus fromDatabaseValue(String value) {
    switch (value.toUpperCase()) {
      case 'EN_PREPARACION':
        return DeliveryStatus.inPreparation;
      case 'LISTO_PARA_RETIRO':
        return DeliveryStatus.readyForPickup;
      case 'EN_CAMINO':
        return DeliveryStatus.inTransit;
      case 'INCIDENCIA':
        return DeliveryStatus.incident;
      case 'ENTREGADA':
        return DeliveryStatus.delivered;
      case 'EN_DISPUTA':
        return DeliveryStatus.disputed;
      case 'COMPLETADA':
        return DeliveryStatus.completed;
      case 'CANCELADA':
        return DeliveryStatus.cancelled;
      case 'PENDIENTE_PREPARACION':
      default:
        return DeliveryStatus.pendingPreparation;
    }
  }
}
