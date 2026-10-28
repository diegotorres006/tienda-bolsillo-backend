import 'package:tienda_bolsillo/models/enums.dart';

/// Modelo de local/tienda del proveedor
///
/// Nota: Actualmente la API devuelve solo IDs de locales en el proveedor.
/// Esta clase se mantiene para uso futuro si se necesita cargar datos completos.
class LocalProveedor {
  final int id;
  final String nombre;
  final String? direccion;
  final double? latitud;
  final double? longitud;
  final bool activo;
  final DateTime createdAt;
  final DateTime updatedAt;

  const LocalProveedor({
    required this.id,
    required this.nombre,
    this.direccion,
    this.latitud,
    this.longitud,
    required this.activo,
    required this.createdAt,
    required this.updatedAt,
  });

  static double? _parseDoubleNullable(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  factory LocalProveedor.fromJson(Map<String, dynamic> json) {
    return LocalProveedor(
      id: LocalProveedor._parseInt(json['id']),
      nombre: json['nombre'] as String? ?? '',
      direccion: json['direccion'] as String?,
      latitud: LocalProveedor._parseDoubleNullable(json['latitud']),
      longitud: LocalProveedor._parseDoubleNullable(json['longitud']),
      activo: json['activo'] as bool? ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'nombre': nombre,
    'direccion': direccion,
    'latitud': latitud,
    'longitud': longitud,
    'activo': activo,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

class ProveedorResponse {
  final int id;
  final String tipoPersona;
  final String? ruc;
  final String? cedula;
  final String? codigoProveedor;
  final String? nombreComercial;
  final String? razonSocial;
  final String? primerNombreRepresentante;
  final String? segundoNombreRepresentante;
  final String? apellidoPaternoRepresentante;
  final String? apellidoMaternoRepresentante;
  final DateTime? fechaNacimientoRepresentante;
  final String? sexoRepresentante;
  final DateTime? fechaInicioActividadComercial;
  final String? vendedorAsignado;
  final EstadoProveedorEnum estado;
  final String? fotoPerfilId;
  final List<int> telefonoIds;
  final List<int> direccionIds;
  final List<int> localIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Si está apagado, cada pedido reservado espera su confirmación
  /// manual antes de que el cliente pueda pagar.
  final bool aceptaPedidosAutomaticamente;

  /// No nulo cuando la sesión es una cuenta delegada de sucursal (Fase 2 /
  /// HU-2a): este Proveedor es el de toda la red, pero el local relevante
  /// para esta sesión es este, no necesariamente el primero de [localIds].
  final int? miLocalOperadoId;

  const ProveedorResponse({
    required this.id,
    required this.tipoPersona,
    this.ruc,
    this.cedula,
    this.codigoProveedor,
    this.nombreComercial,
    this.razonSocial,
    this.primerNombreRepresentante,
    this.segundoNombreRepresentante,
    this.apellidoPaternoRepresentante,
    this.apellidoMaternoRepresentante,
    this.fechaNacimientoRepresentante,
    this.sexoRepresentante,
    this.fechaInicioActividadComercial,
    this.vendedorAsignado,
    required this.estado,
    this.fotoPerfilId,
    required this.telefonoIds,
    required this.direccionIds,
    required this.localIds,
    required this.createdAt,
    required this.updatedAt,
    this.aceptaPedidosAutomaticamente = true,
    this.miLocalOperadoId,
  });

  String get nombreCompleto {
    final partes = <String>[];
    if (primerNombreRepresentante != null &&
        primerNombreRepresentante!.isNotEmpty) {
      partes.add(primerNombreRepresentante!);
    }
    if (apellidoPaternoRepresentante != null &&
        apellidoPaternoRepresentante!.isNotEmpty) {
      partes.add(apellidoPaternoRepresentante!);
    }
    return partes.isNotEmpty ? partes.join(' ') : nombreComercial ?? 'Negocio';
  }

  String get inicial {
    if (primerNombreRepresentante != null &&
        primerNombreRepresentante!.isNotEmpty) {
      return primerNombreRepresentante![0].toUpperCase();
    }
    if (nombreComercial != null && nombreComercial!.isNotEmpty) {
      return nombreComercial![0].toUpperCase();
    }
    return '?';
  }

  int? get primerLocalId =>
      miLocalOperadoId ?? (localIds.isNotEmpty ? localIds.first : null);

  bool get tieneLocales => localIds.isNotEmpty;

  bool get esMiembroDelegado => miLocalOperadoId != null;

  factory ProveedorResponse.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value) {
      if (value == null) return 0;
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    List<int> parseIntList(dynamic value) {
      if (value == null) return [];
      if (value is List) {
        return value.map((e) => parseInt(e)).toList();
      }
      return [];
    }

    DateTime? parseDateNullable(dynamic value) {
      if (value == null) return null;
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value);
      }
      return null;
    }

    return ProveedorResponse(
      id: parseInt(json['id']),
      tipoPersona: json['tipo_persona'] as String? ?? '',
      ruc: json['ruc'] as String?,
      cedula: json['cedula'] as String?,
      codigoProveedor: json['codigo_proveedor'] as String?,
      nombreComercial: json['nombre_comercial'] as String?,
      razonSocial: json['razon_social'] as String?,
      primerNombreRepresentante: json['primer_nombre_representante'] as String?,
      segundoNombreRepresentante:
          json['segundo_nombre_representante'] as String?,
      apellidoPaternoRepresentante:
          json['apellido_paterno_representante'] as String?,
      apellidoMaternoRepresentante:
          json['apellido_materno_representante'] as String?,
      fechaNacimientoRepresentante: parseDateNullable(
        json['fecha_nacimiento_representante'],
      ),
      sexoRepresentante: json['sexo_representante'] as String?,
      fechaInicioActividadComercial: parseDateNullable(
        json['fecha_inicio_actividad_comercial'],
      ),
      vendedorAsignado: json['vendedor_asignado'] as String?,
      estado: EstadoProveedorEnum.fromString(
        json['estado'] as String? ?? 'PENDIENTE',
      ),
      fotoPerfilId: json['foto_perfil_id'] as String?,
      telefonoIds: parseIntList(json['telefono_ids']),
      direccionIds: parseIntList(json['direccion_ids']),
      localIds: parseIntList(json['local_ids']),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      aceptaPedidosAutomaticamente:
          json['acepta_pedidos_automaticamente'] as bool? ?? true,
      miLocalOperadoId: json['mi_local_operado_id'] == null
          ? null
          : parseInt(json['mi_local_operado_id']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'tipo_persona': tipoPersona,
    'ruc': ruc,
    'cedula': cedula,
    'codigo_proveedor': codigoProveedor,
    'nombre_comercial': nombreComercial,
    'razon_social': razonSocial,
    'primer_nombre_representante': primerNombreRepresentante,
    'segundo_nombre_representante': segundoNombreRepresentante,
    'apellido_paterno_representante': apellidoPaternoRepresentante,
    'apellido_materno_representante': apellidoMaternoRepresentante,
    'fecha_nacimiento_representante': fechaNacimientoRepresentante
        ?.toIso8601String(),
    'sexo_representante': sexoRepresentante,
    'fecha_inicio_actividad_comercial': fechaInicioActividadComercial
        ?.toIso8601String(),
    'vendedor_asignado': vendedorAsignado,
    'estado': estado.value,
    'foto_perfil_id': fotoPerfilId,
    'telefono_ids': telefonoIds,
    'direccion_ids': direccionIds,
    'local_ids': localIds,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'mi_local_operado_id': miLocalOperadoId,
  };

  ProveedorResponse copyWith({
    int? id,
    String? tipoPersona,
    String? ruc,
    String? cedula,
    String? codigoProveedor,
    String? nombreComercial,
    String? razonSocial,
    String? primerNombreRepresentante,
    String? segundoNombreRepresentante,
    String? apellidoPaternoRepresentante,
    String? apellidoMaternoRepresentante,
    DateTime? fechaNacimientoRepresentante,
    String? sexoRepresentante,
    DateTime? fechaInicioActividadComercial,
    String? vendedorAsignado,
    EstadoProveedorEnum? estado,
    String? fotoPerfilId,
    List<int>? telefonoIds,
    List<int>? direccionIds,
    List<int>? localIds,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? miLocalOperadoId,
  }) {
    return ProveedorResponse(
      id: id ?? this.id,
      tipoPersona: tipoPersona ?? this.tipoPersona,
      ruc: ruc ?? this.ruc,
      cedula: cedula ?? this.cedula,
      codigoProveedor: codigoProveedor ?? this.codigoProveedor,
      nombreComercial: nombreComercial ?? this.nombreComercial,
      razonSocial: razonSocial ?? this.razonSocial,
      primerNombreRepresentante:
          primerNombreRepresentante ?? this.primerNombreRepresentante,
      segundoNombreRepresentante:
          segundoNombreRepresentante ?? this.segundoNombreRepresentante,
      apellidoPaternoRepresentante:
          apellidoPaternoRepresentante ?? this.apellidoPaternoRepresentante,
      apellidoMaternoRepresentante:
          apellidoMaternoRepresentante ?? this.apellidoMaternoRepresentante,
      fechaNacimientoRepresentante:
          fechaNacimientoRepresentante ?? this.fechaNacimientoRepresentante,
      sexoRepresentante: sexoRepresentante ?? this.sexoRepresentante,
      fechaInicioActividadComercial:
          fechaInicioActividadComercial ?? this.fechaInicioActividadComercial,
      vendedorAsignado: vendedorAsignado ?? this.vendedorAsignado,
      estado: estado ?? this.estado,
      fotoPerfilId: fotoPerfilId ?? this.fotoPerfilId,
      telefonoIds: telefonoIds ?? this.telefonoIds,
      direccionIds: direccionIds ?? this.direccionIds,
      localIds: localIds ?? this.localIds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      miLocalOperadoId: miLocalOperadoId ?? this.miLocalOperadoId,
    );
  }
}
