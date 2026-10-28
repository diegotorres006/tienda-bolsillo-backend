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

  /// Sigue el formato del enum tipo_entrega_enum de la base de datos.
  String get toDatabaseValue {
    switch (this) {
      case DeliveryMethod.pickBox:
      case DeliveryMethod.laarCourier:
        return 'COURIER';
    }
  }

  /// Convierte [value] (valor almacenado en la base de datos, ej.
  /// "COURIER") al método de entrega correspondiente, o `null` si no es
  /// válido.
  static DeliveryMethod? fromDatabaseValue(String value) {
    switch (value.toUpperCase()) {
      case 'COURIER':
        // El registro no distingue submodalidades de COURIER, así que se
        // usa pickBox como valor por defecto.
        return DeliveryMethod.pickBox;
      default:
        return null;
    }
  }
}
