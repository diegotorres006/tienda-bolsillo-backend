import 'package:tienda_bolsillo/models/enums.dart';

/// Endpoint: GET /api/customers/{id}
class ClientePublicResponse {
  final int id;
  final String tipoPersona;
  final bool esExtranjero;
  final String? codigoCliente;
  // Campos de identificación (disponibles solo para el cliente autenticado)
  final String? tipoIdentificacion;
  final String? numeroIdentificacion;
  final String? primerNombre;
  final String? segundoNombre;
  final String? apellidoPaterno;
  final String? apellidoMaterno;
  final DateTime? fechaNacimiento;
  final DateTime? fechaConstitucion;
  final String? sexo;
  final int? edad;
  final EstadoClienteEnum estado;
  final NivelRegistroClienteEnum nivelRegistro;
  final String? fotoPerfilId;
  final List<int> direccionIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ClientePublicResponse({
    required this.id,
    required this.tipoPersona,
    required this.esExtranjero,
    this.codigoCliente,
    this.tipoIdentificacion,
    this.numeroIdentificacion,
    this.primerNombre,
    this.segundoNombre,
    this.apellidoPaterno,
    this.apellidoMaterno,
    this.fechaNacimiento,
    this.fechaConstitucion,
    this.sexo,
    this.edad,
    required this.estado,
    required this.nivelRegistro,
    this.fotoPerfilId,
    required this.direccionIds,
    required this.createdAt,
    required this.updatedAt,
  });

  String get nombreCompleto {
    final partes = <String>[];
    if (primerNombre != null && primerNombre!.isNotEmpty) {
      partes.add(primerNombre!);
    }
    if (apellidoPaterno != null && apellidoPaterno!.isNotEmpty) {
      partes.add(apellidoPaterno!);
    }
    return partes.isNotEmpty ? partes.join(' ') : 'Cliente';
  }

  String get inicial {
    if (primerNombre != null && primerNombre!.isNotEmpty) {
      return primerNombre![0].toUpperCase();
    }
    return 'C';
  }

  String get iniciales {
    final partes = <String>[];
    if (primerNombre != null && primerNombre!.isNotEmpty) {
      partes.add(primerNombre![0].toUpperCase());
    }
    if (apellidoPaterno != null && apellidoPaterno!.isNotEmpty) {
      partes.add(apellidoPaterno![0].toUpperCase());
    }
    return partes.isNotEmpty ? partes.join('') : 'C';
  }

  bool get isActivo => estado == EstadoClienteEnum.activo;

  /// N1_APROBADO es el único nivel que desbloquea pedir/pagar/recibir.
  bool get puedeOperar => nivelRegistro == NivelRegistroClienteEnum.n1Aprobado;

  /// Solo actualiza `fotoPerfilId`, el único campo que la app cambia en
  /// memoria sin refetch (tras subir una foto de perfil).
  ClientePublicResponse copyWithFotoPerfilId(String fotoPerfilId) {
    return ClientePublicResponse(
      id: id,
      tipoPersona: tipoPersona,
      esExtranjero: esExtranjero,
      codigoCliente: codigoCliente,
      tipoIdentificacion: tipoIdentificacion,
      numeroIdentificacion: numeroIdentificacion,
      primerNombre: primerNombre,
      segundoNombre: segundoNombre,
      apellidoPaterno: apellidoPaterno,
      apellidoMaterno: apellidoMaterno,
      fechaNacimiento: fechaNacimiento,
      fechaConstitucion: fechaConstitucion,
      sexo: sexo,
      edad: edad,
      estado: estado,
      nivelRegistro: nivelRegistro,
      fotoPerfilId: fotoPerfilId,
      direccionIds: direccionIds,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  factory ClientePublicResponse.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value) {
      if (value == null) return 0;
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    int? parseIntNullable(dynamic value) {
      if (value == null) return null;
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value);
      return null;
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

    return ClientePublicResponse(
      id: parseInt(json['id']),
      tipoPersona: json['tipo_persona'] as String? ?? 'N',
      esExtranjero: json['es_extranjero'] as bool? ?? false,
      codigoCliente: json['codigo_cliente'] as String?,
      tipoIdentificacion: json['tipo_identificacion'] as String?,
      numeroIdentificacion: json['numero_identificacion'] as String?,
      primerNombre: json['primer_nombre'] as String?,
      segundoNombre: json['segundo_nombre'] as String?,
      apellidoPaterno: json['apellido_paterno'] as String?,
      apellidoMaterno: json['apellido_materno'] as String?,
      fechaNacimiento: parseDateNullable(json['fecha_nacimiento']),
      fechaConstitucion: parseDateNullable(json['fecha_constitucion']),
      sexo: json['sexo'] as String?,
      edad: parseIntNullable(json['edad']),
      estado: EstadoClienteEnum.fromString(
        json['estado'] as String? ?? 'INACTIVO',
      ),
      nivelRegistro: NivelRegistroClienteEnum.fromString(
        json['nivel_registro'] as String? ?? 'N0',
      ),
      fotoPerfilId: json['foto_perfil_id'] as String?,
      direccionIds: parseIntList(json['direccion_ids']),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'tipo_persona': tipoPersona,
    'es_extranjero': esExtranjero,
    'codigo_cliente': codigoCliente,
    'primer_nombre': primerNombre,
    'segundo_nombre': segundoNombre,
    'apellido_paterno': apellidoPaterno,
    'apellido_materno': apellidoMaterno,
    'fecha_nacimiento': fechaNacimiento?.toIso8601String(),
    'fecha_constitucion': fechaConstitucion?.toIso8601String(),
    'sexo': sexo,
    'edad': edad,
    'estado': estado.value,
    'nivel_registro': nivelRegistro.value,
    'foto_perfil_id': fotoPerfilId,
    'direccion_ids': direccionIds,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

class ClienteResponse {
  final int id;
  final String nombre;
  final String apellido;
  final String? telefono;
  final String? email;
  final double? calificacionPromedio;
  final int cantidadCalificaciones;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ClienteResponse({
    required this.id,
    required this.nombre,
    required this.apellido,
    this.telefono,
    this.email,
    this.calificacionPromedio,
    required this.cantidadCalificaciones,
    required this.createdAt,
    required this.updatedAt,
  });

  String get nombreCompleto => '$nombre $apellido';

  String get inicial => nombre.isNotEmpty ? nombre[0].toUpperCase() : '?';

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

  factory ClienteResponse.fromJson(Map<String, dynamic> json) {
    return ClienteResponse(
      id: ClienteResponse._parseInt(json['id']),
      nombre: json['nombre'] as String? ?? '',
      apellido: json['apellido'] as String? ?? '',
      telefono: json['telefono'] as String?,
      email: json['email'] as String?,
      calificacionPromedio: ClienteResponse._parseDoubleNullable(
        json['calificacion_promedio'],
      ),
      cantidadCalificaciones: ClienteResponse._parseInt(
        json['cantidad_calificaciones'],
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'nombre': nombre,
    'apellido': apellido,
    'telefono': telefono,
    'email': email,
    'calificacion_promedio': calificacionPromedio,
    'cantidad_calificaciones': cantidadCalificaciones,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  ClienteResponse copyWith({
    int? id,
    String? nombre,
    String? apellido,
    String? telefono,
    String? email,
    double? calificacionPromedio,
    int? cantidadCalificaciones,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ClienteResponse(
      id: id ?? this.id,
      nombre: nombre ?? this.nombre,
      apellido: apellido ?? this.apellido,
      telefono: telefono ?? this.telefono,
      email: email ?? this.email,
      calificacionPromedio: calificacionPromedio ?? this.calificacionPromedio,
      cantidadCalificaciones:
          cantidadCalificaciones ?? this.cantidadCalificaciones,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
