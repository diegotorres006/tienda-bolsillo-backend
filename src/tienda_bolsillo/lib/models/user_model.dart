/// Credenciales y aceptación legal de un registro nuevo -- la parte común
/// a cliente y proveedor de [RegistroCompleto].
class UsuarioRegistro {
  final String email;
  final String passwordHash;
  final String? numeroDactilar;
  final bool aceptaTerminos;
  final bool aceptaUsoDatos;
  final String rol;

  UsuarioRegistro({
    required this.email,
    required this.passwordHash,
    this.numeroDactilar,
    required this.aceptaTerminos,
    required this.aceptaUsoDatos,
    required this.rol,
  });

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      'password_hash': passwordHash,
      'numero_dactilar': numeroDactilar,
      'acepta_terminos': aceptaTerminos,
      'acepta_uso_datos': aceptaUsoDatos,
      'rol': rol,
      'fecha_aceptacion_terminos': DateTime.now().toIso8601String(),
      'fecha_aceptacion_datos': DateTime.now().toIso8601String(),
    };
  }

  factory UsuarioRegistro.fromJson(Map<String, dynamic> json) {
    return UsuarioRegistro(
      email: json['email'],
      passwordHash: json['password_hash'],
      numeroDactilar: json['numero_dactilar'],
      aceptaTerminos: json['acepta_terminos'] ?? false,
      aceptaUsoDatos: json['acepta_uso_datos'] ?? false,
      rol: json['rol'],
    );
  }
}

/// Datos de identidad de un cliente que se registra, asociados a un
/// [UsuarioRegistro] ya creado (`usuarioId`).
class ClienteRegistro {
  final int usuarioId;
  final String tipoPersona;

  /// Determina el tipo/formato de [tipoIdentificacion] esperado (cédula
  /// local vs. documento de identidad extranjero).
  final bool esExtranjero;
  final String tipoIdentificacion;
  final String numeroIdentificacion;
  final String? primerNombre;
  final String? segundoNombre;
  final String? apellidoPaterno;
  final String? apellidoMaterno;
  final DateTime? fechaNacimiento;
  final String? sexo;

  ClienteRegistro({
    required this.usuarioId,
    required this.tipoPersona,
    required this.esExtranjero,
    required this.tipoIdentificacion,
    required this.numeroIdentificacion,
    this.primerNombre,
    this.segundoNombre,
    this.apellidoPaterno,
    this.apellidoMaterno,
    this.fechaNacimiento,
    this.sexo,
  });

  Map<String, dynamic> toJson() {
    return {
      'usuario_id': usuarioId,
      'tipo_persona': tipoPersona,
      'es_extranjero': esExtranjero,
      'tipo_identificacion': tipoIdentificacion,
      'numero_identificacion': numeroIdentificacion,
      'primer_nombre': primerNombre,
      'segundo_nombre': segundoNombre,
      'apellido_paterno': apellidoPaterno,
      'apellido_materno': apellidoMaterno,
      'fecha_nacimiento': fechaNacimiento?.toIso8601String(),
      'sexo': sexo,
    };
  }

  factory ClienteRegistro.fromJson(Map<String, dynamic> json) {
    return ClienteRegistro(
      usuarioId: json['usuario_id'],
      tipoPersona: json['tipo_persona'],
      esExtranjero: json['es_extranjero'] ?? false,
      tipoIdentificacion: json['tipo_identificacion'],
      numeroIdentificacion: json['numero_identificacion'],
      primerNombre: json['primer_nombre'],
      segundoNombre: json['segundo_nombre'],
      apellidoPaterno: json['apellido_paterno'],
      apellidoMaterno: json['apellido_materno'],
      fechaNacimiento: json['fecha_nacimiento'] != null
          ? DateTime.parse(json['fecha_nacimiento'])
          : null,
      sexo: json['sexo'],
    );
  }
}

/// Datos del negocio y su representante legal para un proveedor que se
/// registra, asociados a un [UsuarioRegistro] ya creado (`usuarioId`).
class ProveedorRegistro {
  final int usuarioId;
  final String tipoPersona;
  final String ruc;
  final String? cedula;
  final String? nombreComercial;
  final String? razonSocial;
  final String? primerNombreRepresentante;
  final String? segundoNombreRepresentante;
  final String? apellidoPaternoRepresentante;
  final String? apellidoMaternoRepresentante;
  final DateTime? fechaNacimientoRepresentante;
  final String? sexoRepresentante;
  final DateTime? fechaCreacionEmpresa;

  ProveedorRegistro({
    required this.usuarioId,
    required this.tipoPersona,
    required this.ruc,
    this.cedula,
    this.nombreComercial,
    this.razonSocial,
    this.primerNombreRepresentante,
    this.segundoNombreRepresentante,
    this.apellidoPaternoRepresentante,
    this.apellidoMaternoRepresentante,
    this.fechaNacimientoRepresentante,
    this.sexoRepresentante,
    this.fechaCreacionEmpresa,
  });

  Map<String, dynamic> toJson() {
    return {
      'usuario_id': usuarioId,
      'tipo_persona': tipoPersona,
      'ruc': ruc,
      'cedula': cedula,
      'nombre_comercial': nombreComercial,
      'razon_social': razonSocial,
      'primer_nombre_representante': primerNombreRepresentante,
      'segundo_nombre_representante': segundoNombreRepresentante,
      'apellido_paterno_representante': apellidoPaternoRepresentante,
      'apellido_materno_representante': apellidoMaternoRepresentante,
      'fecha_nacimiento_representante': fechaNacimientoRepresentante
          ?.toIso8601String(),
      'sexo_representante': sexoRepresentante,
      'fecha_creacion_empresa': fechaCreacionEmpresa?.toIso8601String(),
    };
  }
}

/// Una sucursal (o el local matriz, si [matrizId] es null) de un proveedor.
class LocalProveedor {
  final int proveedorId;
  final int? matrizId;
  final String tipoLocal;
  final String nombreLocal;
  final bool activoRecibirSolicitudes;

  LocalProveedor({
    required this.proveedorId,
    this.matrizId,
    required this.tipoLocal,
    required this.nombreLocal,
    this.activoRecibirSolicitudes = true,
  });

  Map<String, dynamic> toJson() {
    return {
      'proveedor_id': proveedorId,
      'matriz_id': matrizId,
      'tipo_local': tipoLocal,
      'nombre_local': nombreLocal,
      'activo_recibir_solicitudes': activoRecibirSolicitudes,
    };
  }
}

/// Teléfono de contacto, asociado a exactamente uno de cliente, proveedor,
/// partner o local (el resto de los `*Id` quedan null).
class Telefono {
  final int? clienteId;
  final int? proveedorId;
  final int? partnerId;
  final int? localProveedorId;
  final String tipoTelefono;
  final String numero;
  final String? extension;

  Telefono({
    this.clienteId,
    this.proveedorId,
    this.partnerId,
    this.localProveedorId,
    required this.tipoTelefono,
    required this.numero,
    this.extension,
  });

  Map<String, dynamic> toJson() {
    return {
      'cliente_id': clienteId,
      'proveedor_id': proveedorId,
      'partner_id': partnerId,
      'local_proveedor_id': localProveedorId,
      'tipo_telefono': tipoTelefono,
      'numero': numero,
      'extension': extension,
    };
  }
}

/// Dirección física, asociada a exactamente uno de cliente, proveedor,
/// partner o local (el resto de los `*Id` quedan null).
class Direccion {
  final int? clienteId;
  final int? proveedorId;
  final int? partnerId;
  final int? localProveedorId;
  final String tipoDireccion;
  final int? provinciaId;
  final int? cantonId;
  final int? parroquiaId;
  final String? zona;
  final String? barrio;
  final String? sector;
  final String? avenidaPrincipal;
  final String? avenidaSecundaria;
  final String? numeroCasa;
  final String referencia;
  final String? detalles;
  final double latitud;
  final double longitud;
  final bool esPrincipal;

  Direccion({
    this.clienteId,
    this.proveedorId,
    this.partnerId,
    this.localProveedorId,
    required this.tipoDireccion,
    this.provinciaId,
    this.cantonId,
    this.parroquiaId,
    this.zona,
    this.barrio,
    this.sector,
    this.avenidaPrincipal,
    this.avenidaSecundaria,
    this.numeroCasa,
    required this.referencia,
    this.detalles,
    required this.latitud,
    required this.longitud,
    this.esPrincipal = false,
  });

  Map<String, dynamic> toJson() {
    return {
      'cliente_id': clienteId,
      'proveedor_id': proveedorId,
      'partner_id': partnerId,
      'local_proveedor_id': localProveedorId,
      'tipo_direccion': tipoDireccion,
      'provincia_id': provinciaId,
      'canton_id': cantonId,
      'parroquia_id': parroquiaId,
      'zona': zona,
      'barrio': barrio,
      'sector': sector,
      'avenida_principal': avenidaPrincipal,
      'avenida_secundaria': avenidaSecundaria,
      'numero_casa': numeroCasa,
      'referencia': referencia,
      'detalles': detalles,
      'latitud': latitud,
      'longitud': longitud,
      'es_principal': esPrincipal,
    };
  }
}

/// Documento de habilitación de un proveedor o partner (ej. RUC, permiso
/// de funcionamiento) subido durante el registro.
class DocumentoHabilitante {
  final int? proveedorId;
  final int? partnerId;
  final String tipoDocumento;
  final String nombreArchivo;
  final String rutaArchivo;
  final String? observaciones;

  DocumentoHabilitante({
    this.proveedorId,
    this.partnerId,
    required this.tipoDocumento,
    required this.nombreArchivo,
    required this.rutaArchivo,
    this.observaciones,
  });

  Map<String, dynamic> toJson() {
    return {
      'proveedor_id': proveedorId,
      'partner_id': partnerId,
      'tipo_documento': tipoDocumento,
      'nombre_archivo': nombreArchivo,
      'ruta_archivo': rutaArchivo,
      'observaciones': observaciones,
    };
  }
}

/// Payload completo de un registro: agrupa [UsuarioRegistro] con los datos
/// específicos de cliente o proveedor (uno de los dos, no ambos) y sus
/// locales/teléfonos/direcciones/documentos asociados.
class RegistroCompleto {
  final UsuarioRegistro usuario;
  final ClienteRegistro? cliente;
  final ProveedorRegistro? proveedor;
  final List<LocalProveedor>? locales;
  final List<Telefono> telefonos;
  final List<Direccion> direcciones;
  final List<DocumentoHabilitante>? documentos;

  RegistroCompleto({
    required this.usuario,
    this.cliente,
    this.proveedor,
    this.locales,
    required this.telefonos,
    required this.direcciones,
    this.documentos,
  });

  Map<String, dynamic> toJson() {
    return {
      'usuario': usuario.toJson(),
      'cliente': cliente?.toJson(),
      'proveedor': proveedor?.toJson(),
      'locales': locales?.map((l) => l.toJson()).toList(),
      'telefonos': telefonos.map((t) => t.toJson()).toList(),
      'direcciones': direcciones.map((d) => d.toJson()).toList(),
      'documentos': documentos?.map((doc) => doc.toJson()).toList(),
    };
  }
}

/// Representación plana (mutable, campos sueltos en vez de sub-objetos) de
/// un registro de cliente o proveedor -- alternativa a la forma normalizada
/// de [RegistroCompleto].
class UserRegistrationModel {
  String? tipoUsuario;
  String? tipoPersona;
  String? email;
  String? password;
  String? numeroTelefono;
  String? tipoIdentificacion;
  String? numeroIdentificacion;
  String? nombreComercial;
  String? razonSocial;
  String? primerNombre;
  String? segundoNombre;
  String? apellidoPaterno;
  String? apellidoMaterno;
  String? sexo;
  String? fechaNacimiento;
  String? numeroDactilar;
  String? tipoLocal;
  String? nombreLocal;
  String? provinciaId;
  String? cantonId;
  String? parroquiaId;
  String? zona;
  String? barrio;
  String? sector;
  String? callePrincipal;
  String? calleSecundaria;
  String? numeroCasa;
  String? referencia;
  bool aceptaTerminos;
  bool aceptaUsoDatos;
  String? fechaCreacionEmpresa;
  String? vendedorAsignado;
  bool? activoRecibirSolicitudes;

  UserRegistrationModel({
    this.tipoUsuario,
    this.tipoPersona,
    this.email,
    this.password,
    this.numeroTelefono,
    this.tipoIdentificacion,
    this.numeroIdentificacion,
    this.nombreComercial,
    this.razonSocial,
    this.primerNombre,
    this.segundoNombre,
    this.apellidoPaterno,
    this.apellidoMaterno,
    this.sexo,
    this.fechaNacimiento,
    this.numeroDactilar,
    this.tipoLocal,
    this.nombreLocal,
    this.provinciaId,
    this.cantonId,
    this.parroquiaId,
    this.zona,
    this.barrio,
    this.sector,
    this.callePrincipal,
    this.calleSecundaria,
    this.numeroCasa,
    this.referencia,
    this.aceptaTerminos = false,
    this.aceptaUsoDatos = false,
    this.fechaCreacionEmpresa,
    this.vendedorAsignado,
    this.activoRecibirSolicitudes,
  });

  Map<String, dynamic> toJson() {
    return {
      'tipo_usuario': tipoUsuario,
      'tipo_persona': tipoPersona,
      'email': email,
      'password': password,
      'numero_telefono': numeroTelefono,
      'tipo_identificacion': tipoIdentificacion,
      'numero_identificacion': numeroIdentificacion,
      'nombre_comercial': nombreComercial,
      'razon_social': razonSocial,
      'primer_nombre': primerNombre,
      'segundo_nombre': segundoNombre,
      'apellido_paterno': apellidoPaterno,
      'apellido_materno': apellidoMaterno,
      'sexo': sexo,
      'fecha_nacimiento': fechaNacimiento,
      'numero_dactilar': numeroDactilar,
      'tipo_local': tipoLocal,
      'nombre_local': nombreLocal,
      'provincia_id': provinciaId,
      'canton_id': cantonId,
      'parroquia_id': parroquiaId,
      'zona': zona,
      'barrio': barrio,
      'sector': sector,
      'calle_principal': callePrincipal,
      'calle_secundaria': calleSecundaria,
      'numero_casa': numeroCasa,
      'referencia': referencia,
      'acepta_terminos': aceptaTerminos,
      'acepta_uso_datos': aceptaUsoDatos,
      'fecha_creacion_empresa': fechaCreacionEmpresa,
      'vendedor_asignado': vendedorAsignado,
      'activo_recibir_solicitudes': activoRecibirSolicitudes,
    };
  }
}
