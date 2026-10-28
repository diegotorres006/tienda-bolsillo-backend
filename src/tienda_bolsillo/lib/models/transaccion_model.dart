library;

import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart' show LocalInfo;

bool validarRucEcuatoriano(String ruc) {
  if (ruc.length != 13) return false;
  if (RegExp(r'^0+?$').hasMatch(ruc)) return false; // No permitir solo ceros
  final provincia = int.tryParse(ruc.substring(0, 2));
  if (provincia == null || provincia < 1 || provincia > 24) return false;
  final tercerDigito = int.tryParse(ruc.substring(2, 3));
  if (tercerDigito == null || tercerDigito > 6) return false;
  // Validación de los primeros 10 dígitos como cédula
  int suma = 0;
  for (int i = 0; i < 9; i++) {
    int digito = int.parse(ruc[i]);
    if (i % 2 == 0) {
      digito *= 2;
      if (digito > 9) digito -= 9;
    }
    suma += digito;
  }
  int decena = ((suma / 10).ceil()) * 10;
  int digitoVerificador = decena - suma;
  if (digitoVerificador == 10) digitoVerificador = 0;
  if (digitoVerificador != int.parse(ruc[9])) return false;
  // Los últimos 3 dígitos deben ser mayores a 0
  if (int.tryParse(ruc.substring(10, 13)) == 0) return false;
  return true;
}

enum EstadoTransaccion {
  pendiente('PENDIENTE'),
  validada('VERIFICADO'),
  anulada('CANCELADO');

  final String value;
  const EstadoTransaccion(this.value);

  static EstadoTransaccion fromString(String value) {
    return EstadoTransaccion.values.firstWhere(
      (e) => e.value == value.toUpperCase(),
      orElse: () => EstadoTransaccion.pendiente,
    );
  }

  String get label {
    switch (this) {
      case EstadoTransaccion.pendiente:
        return 'Pendiente';
      case EstadoTransaccion.validada:
        return 'Validada';
      case EstadoTransaccion.anulada:
        return 'Anulada';
    }
  }
}

class TransferenciaCreateRequest {
  final int? cuentaOrigenId;
  final int cuentaDestinoId;
  final String? referencia;

  const TransferenciaCreateRequest({
    this.cuentaOrigenId,
    required this.cuentaDestinoId,
    this.referencia,
  });

  Map<String, dynamic> toJson() => {
    if (cuentaOrigenId != null) 'cuenta_origen_id': cuentaOrigenId,
    'cuenta_destino_id': cuentaDestinoId,
    if (referencia != null) 'referencia': referencia,
  };
}

class TransferenciaUpdateRequest {
  final String? referencia;

  /// Puede cambiar en un reenvío: si el cliente transfirió a otra cuenta del
  /// negocio, guardar la anterior haría que revisen la equivocada.
  final int? cuentaDestinoId;

  const TransferenciaUpdateRequest({this.referencia, this.cuentaDestinoId});

  Map<String, dynamic> toJson() => {
    if (referencia != null) 'referencia': referencia,
    if (cuentaDestinoId != null) 'cuenta_destino_id': cuentaDestinoId,
  };
}

/// Request para crear una transacción (POST /api/transacciones/)
class TransaccionCreateRequest {
  final int? ordenId;
  final int proveedorId;
  final double montoTotal;
  final String metodoPago;
  final String? fechaPago;
  final String?
  contenidoBase64; // Foto comprobante en Base64; no aplica a CONTRAENTREGA
  final TransferenciaCreateRequest? transferencia;

  const TransaccionCreateRequest({
    this.ordenId,
    required this.proveedorId,
    required this.montoTotal,
    this.metodoPago = 'TRANSFERENCIA',
    this.fechaPago,
    this.contenidoBase64,
    this.transferencia,
  });

  Map<String, dynamic> toJson() => {
    if (ordenId != null) 'orden_id': ordenId,
    'proveedor_id': proveedorId,
    'monto_total': montoTotal,
    'metodo_pago': metodoPago,
    if (fechaPago != null) 'fecha_pago': fechaPago,
    if (contenidoBase64 != null) 'contenido_base64': contenidoBase64,
    if (transferencia != null) 'transferencia': transferencia!.toJson(),
  };
}

/// Request para actualizar una transacción (PUT /api/transacciones/{id})
class TransaccionUpdateRequest {
  final double? montoTotal;
  final String? fechaPago;
  final String? contenidoBase64;
  final TransferenciaUpdateRequest? transferencia;

  const TransaccionUpdateRequest({
    this.montoTotal,
    this.fechaPago,
    this.contenidoBase64,
    this.transferencia,
  });

  Map<String, dynamic> toJson() => {
    if (montoTotal != null) 'monto_total': montoTotal,
    if (fechaPago != null) 'fecha_pago': fechaPago,
    if (contenidoBase64 != null) 'contenido_base64': contenidoBase64,
    if (transferencia != null) 'transferencia': transferencia!.toJson(),
  };

  bool get hasUpdates =>
      montoTotal != null ||
      fechaPago != null ||
      contenidoBase64 != null ||
      transferencia != null;
}

class EntregaEstadoUpdateRequest {
  final DeliveryStatus estado;
  final String? codigoSeguimiento;
  final String? observaciones;

  const EntregaEstadoUpdateRequest({
    required this.estado,
    this.codigoSeguimiento,
    this.observaciones,
  });

  Map<String, dynamic> toJson() => {
    'estado': estado.toDatabaseValue,
    if (codigoSeguimiento != null) 'codigo_seguimiento': codigoSeguimiento,
    if (observaciones != null) 'observaciones': observaciones,
  };
}

class EntregaConfirmRequest {
  final String? codigoConfirmacion;

  const EntregaConfirmRequest({this.codigoConfirmacion});

  Map<String, dynamic> toJson() => {
    if (codigoConfirmacion != null) 'codigo_confirmacion': codigoConfirmacion,
  };
}

/// Información del banco (GET /api/bancos/{id})
class BancoInfo {
  final int id;
  final String nombreBanco;
  final String? codigoBanco;
  final String tipoEntidad;
  final String estado;

  const BancoInfo({
    required this.id,
    required this.nombreBanco,
    this.codigoBanco,
    this.tipoEntidad = 'BANCO',
    this.estado = 'ACTIVO',
  });

  /// Solo un Banco ofrece cuenta Corriente; cooperativas y mutualistas
  /// solo ofrecen Ahorros.
  bool get esBanco => tipoEntidad == 'BANCO';

  factory BancoInfo.fromJson(Map<String, dynamic> json) {
    return BancoInfo(
      id: json['id'] as int? ?? 0,
      nombreBanco: json['nombre_banco'] as String? ?? '',
      codigoBanco: json['codigo_banco'] as String?,
      tipoEntidad: json['tipo_entidad'] as String? ?? 'BANCO',
      estado: json['estado'] as String? ?? 'ACTIVO',
    );
  }
}

/// Información de una cuenta bancaria (GET /api/cuentas/{id})
class CuentaInfo {
  CuentaInfo copyWith({
    int? id,
    int? bancoId,
    int? usuarioId,
    String? numeroCuenta,
    String? tipoCuenta,
    String? nombreTitular,
    String? ciRuc,
    String? email,
    String? estado,
    BancoInfo? banco,
  }) {
    return CuentaInfo(
      id: id ?? this.id,
      bancoId: bancoId ?? this.bancoId,
      usuarioId: usuarioId ?? this.usuarioId,
      numeroCuenta: numeroCuenta ?? this.numeroCuenta,
      tipoCuenta: tipoCuenta ?? this.tipoCuenta,
      nombreTitular: nombreTitular ?? this.nombreTitular,
      ciRuc: ciRuc ?? this.ciRuc,
      email: email ?? this.email,
      estado: estado ?? this.estado,
      banco: banco ?? this.banco,
    );
  }

  final int id;
  final int bancoId;
  final int? usuarioId;
  final String numeroCuenta;
  final String tipoCuenta; // 'CORRIENTE' | 'AHORROS'
  final String nombreTitular;
  final String ciRuc;
  final String? email;
  final String estado;
  final BancoInfo? banco;

  const CuentaInfo({
    required this.id,
    required this.bancoId,
    this.usuarioId,
    required this.numeroCuenta,
    required this.tipoCuenta,
    required this.nombreTitular,
    required this.ciRuc,
    this.email,
    this.estado = 'ACTIVO',
    this.banco,
  });

  factory CuentaInfo.fromJson(Map<String, dynamic> json) {
    return CuentaInfo(
      id: json['id'] as int? ?? 0,
      bancoId: json['banco_id'] as int? ?? 0,
      usuarioId: json['usuario_id'] as int?,
      numeroCuenta: json['numero_cuenta'] as String? ?? '',
      tipoCuenta: json['tipo_cuenta'] as String? ?? '',
      nombreTitular: json['nombre_titular'] as String? ?? '',
      ciRuc: json['ci_ruc'] as String? ?? '',
      email: json['email'] as String?,
      estado: json['estado'] as String? ?? 'ACTIVO',
      banco: json['banco'] != null
          ? BancoInfo.fromJson(json['banco'] as Map<String, dynamic>)
          : null,
    );
  }

  String get tipoCuentaLabel {
    switch (tipoCuenta.toUpperCase()) {
      case 'CORRIENTE':
        return 'Cuenta Corriente';
      case 'AHORROS':
        return 'Cuenta de Ahorros';
      default:
        return tipoCuenta;
    }
  }
}

class TransferenciaInfo {
  final int id;
  final int? cuentaOrigenId;
  final int cuentaDestinoId;
  final int transaccionId;
  final String? referencia;
  final String? fechaTransferencia;
  final CuentaInfo? cuentaOrigen;
  final CuentaInfo? cuentaDestino;

  const TransferenciaInfo({
    required this.id,
    this.cuentaOrigenId,
    required this.cuentaDestinoId,
    required this.transaccionId,
    this.referencia,
    this.fechaTransferencia,
    this.cuentaOrigen,
    this.cuentaDestino,
  });

  factory TransferenciaInfo.fromJson(Map<String, dynamic> json) {
    return TransferenciaInfo(
      id: json['id'] as int? ?? 0,
      cuentaOrigenId: json['cuenta_origen_id'] as int?,
      cuentaDestinoId: json['cuenta_destino_id'] as int? ?? 0,
      transaccionId: json['transaccion_id'] as int? ?? 0,
      referencia: json['referencia'] as String?,
      fechaTransferencia: json['fecha_transferencia'] as String?,
      cuentaOrigen: json['cuenta_origen'] != null
          ? CuentaInfo.fromJson(json['cuenta_origen'] as Map<String, dynamic>)
          : null,
      cuentaDestino: json['cuenta_destino'] != null
          ? CuentaInfo.fromJson(json['cuenta_destino'] as Map<String, dynamic>)
          : null,
    );
  }
}

/// Metadatos del comprobante. Los bytes se piden aparte, en binario:
/// incrustarlos hacía que cualquier listado de transacciones arrastrara
/// todas las fotos aunque no se mostrara ninguna.
class ImagenTransferenciaInfo {
  final String id;
  final String mimeType;
  final DateTime? createdAt;

  const ImagenTransferenciaInfo({
    required this.id,
    required this.mimeType,
    this.createdAt,
  });

  factory ImagenTransferenciaInfo.fromJson(Map<String, dynamic> json) {
    return ImagenTransferenciaInfo(
      id: json['id']?.toString() ?? '',
      mimeType: json['mime_type'] as String? ?? 'image/jpeg',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
    );
  }
}

class PaginatedTransaccionResponse {
  final List<TransaccionResponse> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  const PaginatedTransaccionResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  factory PaginatedTransaccionResponse.fromJson(Map<String, dynamic> json) {
    return PaginatedTransaccionResponse(
      items: (json['items'] as List<dynamic>? ?? [])
          .map((e) => TransaccionResponse.fromJson(e as Map<String, dynamic>))
          .toList(),
      page: json['page'] as int? ?? 1,
      limit: json['limit'] as int? ?? 10,
      total: json['total'] as int? ?? 0,
      totalPages: json['total_pages'] as int? ?? 0,
    );
  }
}

/// Respuesta de transacción (GET, POST, PUT, PATCH)
class TransaccionResponse {
  final int id;
  final int? ordenId;
  final int clienteId;
  final int proveedorId;
  final double montoTotal;
  final double? comisionPlataforma;
  final String? urlFotoTransferencia;
  final String metodoPago;
  final String? fechaPago;
  final String? fechaEntrega;
  final String? codigoVerificacion;

  /// Por qué se rechazó el comprobante anterior. El cliente necesita
  /// verlo al volver a pagar, no solo en la notificación que quizá
  /// descartó.
  final String? motivoAnulacion;
  final String? notaAnulacion;
  final EstadoTransaccion estado;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final ImagenTransferenciaInfo? imagen;
  final List<TransferenciaInfo> transferencias;
  final DeliveryModel? entrega;

  final LocalInfo? local;

  bool get esPagoLocal => metodoPago == 'CONTRAENTREGA';

  const TransaccionResponse({
    required this.id,
    this.ordenId,
    required this.clienteId,
    required this.proveedorId,
    required this.montoTotal,
    this.comisionPlataforma,
    this.urlFotoTransferencia,
    required this.metodoPago,
    this.fechaPago,
    this.fechaEntrega,
    this.codigoVerificacion,
    this.motivoAnulacion,
    this.notaAnulacion,
    required this.estado,
    this.createdAt,
    this.updatedAt,
    this.imagen,
    this.transferencias = const [],
    this.entrega,
    this.local,
  });

  static double _parseDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  factory TransaccionResponse.fromJson(Map<String, dynamic> json) {
    return TransaccionResponse(
      id: _parseInt(json['id']),
      ordenId: json['orden_id'] != null ? _parseInt(json['orden_id']) : null,
      clienteId: _parseInt(json['cliente_id']),
      proveedorId: _parseInt(json['proveedor_id']),
      montoTotal: _parseDouble(json['monto_total']),
      comisionPlataforma: json['comision_plataforma'] != null
          ? _parseDouble(json['comision_plataforma'])
          : null,
      urlFotoTransferencia: json['url_foto_transferencia'] as String?,
      metodoPago: json['metodo_pago'] as String? ?? 'TRANSFERENCIA',
      fechaPago: json['fecha_pago'] as String?,
      fechaEntrega: json['fecha_entrega'] as String?,
      codigoVerificacion: json['codigo_verificacion'] as String?,
      motivoAnulacion: json['motivo_anulacion'] as String?,
      notaAnulacion: json['nota_anulacion'] as String?,
      estado: EstadoTransaccion.fromString(
        json['estado'] as String? ?? 'PENDIENTE',
      ),
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : null,
      imagen: json['imagen'] != null
          ? ImagenTransferenciaInfo.fromJson(
              json['imagen'] as Map<String, dynamic>,
            )
          : null,
      transferencias: (json['transferencias'] as List<dynamic>? ?? [])
          .map((t) => TransferenciaInfo.fromJson(t as Map<String, dynamic>))
          .toList(),
      entrega: json['entrega'] != null
          ? DeliveryModel.fromJson(json['entrega'] as Map<String, dynamic>)
          : null,
      local: json['local'] != null
          ? LocalInfo.fromJson(json['local'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'orden_id': ordenId,
    'cliente_id': clienteId,
    'proveedor_id': proveedorId,
    'monto_total': montoTotal,
    'comision_plataforma': comisionPlataforma,
    'url_foto_transferencia': urlFotoTransferencia,
    'metodo_pago': metodoPago,
    'fecha_pago': fechaPago,
    'fecha_entrega': fechaEntrega,
    'codigo_verificacion': codigoVerificacion,
    'estado': estado.value,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
    'entrega': entrega?.toJson(),
    'local': local?.toJson(),
  };

  TransaccionResponse copyWith({
    int? id,
    int? ordenId,
    int? clienteId,
    int? proveedorId,
    double? montoTotal,
    double? comisionPlataforma,
    String? urlFotoTransferencia,
    String? metodoPago,
    String? fechaPago,
    String? fechaEntrega,
    String? codigoVerificacion,
    EstadoTransaccion? estado,
    DateTime? createdAt,
    DateTime? updatedAt,
    ImagenTransferenciaInfo? imagen,
    List<TransferenciaInfo>? transferencias,
    DeliveryModel? entrega,
    LocalInfo? local,
  }) {
    return TransaccionResponse(
      id: id ?? this.id,
      ordenId: ordenId ?? this.ordenId,
      clienteId: clienteId ?? this.clienteId,
      proveedorId: proveedorId ?? this.proveedorId,
      montoTotal: montoTotal ?? this.montoTotal,
      comisionPlataforma: comisionPlataforma ?? this.comisionPlataforma,
      urlFotoTransferencia: urlFotoTransferencia ?? this.urlFotoTransferencia,
      metodoPago: metodoPago ?? this.metodoPago,
      fechaPago: fechaPago ?? this.fechaPago,
      fechaEntrega: fechaEntrega ?? this.fechaEntrega,
      codigoVerificacion: codigoVerificacion ?? this.codigoVerificacion,
      estado: estado ?? this.estado,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      imagen: imagen ?? this.imagen,
      transferencias: transferencias ?? this.transferencias,
      entrega: entrega ?? this.entrega,
      local: local ?? this.local,
    );
  }
}
