export 'package:tienda_bolsillo/models/cliente_direccion_model.dart'
    show GeoItemModel;

class ProveedorDireccionModel {
  final int id;
  final int? localProveedorId;
  final String tipoDireccion;
  final int? provinciaId;
  final String provinciaNombre;
  final int? cantonId;
  final String cantonNombre;
  final int? parroquiaId;
  final String parroquiaNombre;
  final String? avenidaPrincipal;
  final String? avenidaSecundaria;
  final String? numeroCasa;
  final String referencia;
  final String? detalles;
  final double latitud;
  final double longitud;
  final String? coordenadaGoogleMaps;
  final bool esPrincipal;

  const ProveedorDireccionModel({
    required this.id,
    this.localProveedorId,
    required this.tipoDireccion,
    this.provinciaId,
    this.provinciaNombre = '',
    this.cantonId,
    this.cantonNombre = '',
    this.parroquiaId,
    this.parroquiaNombre = '',
    this.avenidaPrincipal,
    this.avenidaSecundaria,
    this.numeroCasa,
    required this.referencia,
    this.detalles,
    required this.latitud,
    required this.longitud,
    this.coordenadaGoogleMaps,
    required this.esPrincipal,
  });

  String get descripcionCorta {
    final partes = <String>[];
    if (avenidaPrincipal != null && avenidaPrincipal!.isNotEmpty) {
      partes.add(avenidaPrincipal!);
      if (avenidaSecundaria != null && avenidaSecundaria!.isNotEmpty) {
        partes.add('y ${avenidaSecundaria!}');
      }
    }
    if (cantonNombre.isNotEmpty) partes.add(cantonNombre);
    return partes.isNotEmpty ? partes.join(', ') : referencia;
  }

  String get descripcionCompleta {
    final partes = <String>[];
    if (avenidaPrincipal != null && avenidaPrincipal!.isNotEmpty) {
      partes.add(avenidaPrincipal!);
      if (avenidaSecundaria != null && avenidaSecundaria!.isNotEmpty) {
        partes.add('y ${avenidaSecundaria!}');
      }
      if (numeroCasa != null && numeroCasa!.isNotEmpty) {
        partes.add(numeroCasa!);
      }
    }
    if (parroquiaNombre.isNotEmpty) partes.add(parroquiaNombre);
    if (cantonNombre.isNotEmpty) partes.add(cantonNombre);
    if (partes.isEmpty) partes.add(referencia);
    return partes.join(', ');
  }

  bool get tieneGps => latitud != 0.0 || longitud != 0.0;

  factory ProveedorDireccionModel.fromJson(Map<String, dynamic> json) {
    return ProveedorDireccionModel(
      id: json['id'] as int,
      localProveedorId: json['local_proveedor_id'] as int?,
      tipoDireccion: json['tipo_direccion'] as String? ?? '',
      provinciaId: (json['provincia'] as Map<String, dynamic>?)?['id'] as int?,
      provinciaNombre:
          (json['provincia'] as Map<String, dynamic>?)?['nombre'] as String? ??
          '',
      cantonId: (json['canton'] as Map<String, dynamic>?)?['id'] as int?,
      cantonNombre:
          (json['canton'] as Map<String, dynamic>?)?['nombre'] as String? ?? '',
      parroquiaId: (json['parroquia'] as Map<String, dynamic>?)?['id'] as int?,
      parroquiaNombre:
          (json['parroquia'] as Map<String, dynamic>?)?['nombre'] as String? ??
          '',
      avenidaPrincipal: json['avenida_principal'] as String?,
      avenidaSecundaria: json['avenida_secundaria'] as String?,
      numeroCasa: json['numero_casa'] as String?,
      referencia: json['referencia'] as String? ?? '',
      detalles: json['detalles'] as String?,
      latitud: double.tryParse('${json['latitud']}') ?? 0.0,
      longitud: double.tryParse('${json['longitud']}') ?? 0.0,
      coordenadaGoogleMaps: json['coordenada_google_maps'] as String?,
      esPrincipal: json['es_principal'] as bool? ?? false,
    );
  }
}
