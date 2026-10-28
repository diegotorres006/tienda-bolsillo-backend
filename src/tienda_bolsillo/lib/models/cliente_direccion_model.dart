class GeoItemModel {
  final int id;
  final String nombre;

  const GeoItemModel({required this.id, required this.nombre});

  factory GeoItemModel.fromJson(Map<String, dynamic> json) {
    return GeoItemModel(
      id: json['id'] as int,
      nombre: json['nombre'] as String? ?? '',
    );
  }
}

/// Dirección de la libreta del cliente; provincia/cantón/parroquia las
/// deriva el backend del punto marcado en el mapa.
class ClienteDireccionModel {
  /// 0 cuando el objeto viene del snapshot de un pedido en vez de la libreta:
  /// ese destino no corresponde a ninguna fila guardada.
  final int id;
  final double? latitud;
  final double? longitud;
  final int? provinciaId;
  final String provinciaNombre;
  final int? cantonId;
  final String cantonNombre;
  final int? parroquiaId;
  final String parroquiaNombre;
  final String? callePrincipal;
  final String? calleSecundaria;
  final String? numeroCasa;
  final String referencia;
  final bool esPrincipal;
  final bool isLocked;

  const ClienteDireccionModel({
    required this.id,
    this.latitud,
    this.longitud,
    this.provinciaId,
    this.provinciaNombre = '',
    this.cantonId,
    this.cantonNombre = '',
    this.parroquiaId,
    this.parroquiaNombre = '',
    this.callePrincipal,
    this.calleSecundaria,
    this.numeroCasa,
    required this.referencia,
    required this.esPrincipal,
    this.isLocked = false,
  });

  /// Direcciones guardadas antes de que el pedido llevara ubicación explícita
  /// no tienen punto en el mapa: hay que pedirlo antes de usarlas.
  bool get tieneUbicacion => latitud != null && longitud != null;

  /// Las calles ya no son obligatorias, así que el nombre visible cae en
  /// cascada: calles, si no la referencia, si no el cantón derivado.
  String get descripcionCorta {
    final calles = [
      callePrincipal,
      calleSecundaria,
    ].where((c) => c != null && c.trim().isNotEmpty).join(' y ');
    if (calles.isNotEmpty) return calles;
    if (referencia.trim().isNotEmpty) return referencia;
    return cantonNombre.isNotEmpty ? cantonNombre : 'Ubicación guardada';
  }

  String get descripcionCompleta {
    final partes = [
      callePrincipal,
      calleSecundaria,
      numeroCasa,
      referencia,
      cantonNombre,
    ].where((p) => p != null && p.trim().isNotEmpty).toList();
    return partes.join(', ');
  }

  factory ClienteDireccionModel.fromJson(Map<String, dynamic> json) {
    return ClienteDireccionModel(
      id: (json['id'] as int?) ?? 0,
      latitud: _parseDouble(json['latitud']),
      longitud: _parseDouble(json['longitud']),
      provinciaId: json['provincia_id'] as int?,
      provinciaNombre: json['provincia_nombre'] as String? ?? '',
      cantonId: json['canton_id'] as int?,
      cantonNombre: json['canton_nombre'] as String? ?? '',
      parroquiaId: json['parroquia_id'] as int?,
      parroquiaNombre: json['parroquia_nombre'] as String? ?? '',
      callePrincipal: json['calle_principal'] as String?,
      calleSecundaria: json['calle_secundaria'] as String?,
      numeroCasa: json['numero_casa'] as String?,
      referencia: json['referencia'] as String? ?? '',
      esPrincipal: json['es_principal'] as bool? ?? false,
      isLocked: json['is_locked'] as bool? ?? false,
    );
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }
}
