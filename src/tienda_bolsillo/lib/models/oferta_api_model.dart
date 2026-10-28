import 'package:tienda_bolsillo/models/enums.dart';

class _JsonParser {
  static double? parseDoubleNullable(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static double parseDouble(dynamic value) {
    return parseDoubleNullable(value) ?? 0.0;
  }

  static int? parseIntNullable(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static int parseInt(dynamic value) {
    return parseIntNullable(value) ?? 0;
  }
}

class DetalleOferta {
  final String? nombreProducto;
  final String? descripcionProducto;
  final double? precioUnitario;
  final int? cantidad;
  final double? subtotalLinea;

  const DetalleOferta({
    this.nombreProducto,
    this.descripcionProducto,
    this.precioUnitario,
    this.cantidad,
    this.subtotalLinea,
  });

  factory DetalleOferta.fromJson(Map<String, dynamic> json) {
    return DetalleOferta(
      nombreProducto: json['nombre_producto'] as String?,
      descripcionProducto: json['descripcion_producto'] as String?,
      precioUnitario: _JsonParser.parseDoubleNullable(json['precio_unitario']),
      cantidad: _JsonParser.parseIntNullable(json['cantidad']),
      subtotalLinea: _JsonParser.parseDoubleNullable(json['subtotal_linea']),
    );
  }

  Map<String, dynamic> toJson() => {
    if (nombreProducto != null) 'nombre_producto': nombreProducto,
    if (descripcionProducto != null)
      'descripcion_producto': descripcionProducto,
    if (precioUnitario != null) 'precio_unitario': precioUnitario,
    if (cantidad != null) 'cantidad': cantidad,
    if (subtotalLinea != null) 'subtotal_linea': subtotalLinea,
  };
}

class OfertaEntrega {
  final TipoEntregaOfertaEnum tipoEntrega;
  final int? tiempoEstimadoMinutos;
  final double recargo;
  final double total;
  final bool seleccionada;

  const OfertaEntrega({
    required this.tipoEntrega,
    this.tiempoEstimadoMinutos,
    required this.recargo,
    required this.total,
    this.seleccionada = false,
  });

  // 0 significa "el proveedor nunca lo estimó" (mismo criterio que el
  // backend en `_minimum_tiempo`), no "0 minutos" -- el schema manda un
  // int no nulo aunque no se haya cargado, así que null solo no alcanza
  // para detectarlo.
  bool get tieneEta =>
      tiempoEstimadoMinutos != null && tiempoEstimadoMinutos! > 0;

  factory OfertaEntrega.fromJson(Map<String, dynamic> json) {
    return OfertaEntrega(
      tipoEntrega: TipoEntregaOfertaEnum.fromString(
        json['tipo_entrega'] as String? ?? 'RETIRO_TIENDA',
      ),
      tiempoEstimadoMinutos: _JsonParser.parseIntNullable(
        json['tiempo_estimado_minutos'],
      ),
      recargo: _JsonParser.parseDouble(json['recargo']),
      total: _JsonParser.parseDouble(json['total']),
      seleccionada: json['seleccionada'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'tipo_entrega': tipoEntrega.value,
    if (tiempoEstimadoMinutos != null)
      'tiempo_estimado_minutos': tiempoEstimadoMinutos,
    'recargo': recargo,
    'total': total,
    'seleccionada': seleccionada,
  };
}

class OfertaLogistica {
  final OfertaEntrega? retiroTienda;
  final OfertaEntrega? envioDomicilio;

  const OfertaLogistica({this.retiroTienda, this.envioDomicilio});

  bool get ofreceRetiroTienda => retiroTienda != null;
  bool get ofreceEnvioDomicilio => envioDomicilio != null;

  List<TipoEntregaOfertaEnum> get modalidadesDisponibles {
    final modalidades = <TipoEntregaOfertaEnum>[];
    if (ofreceRetiroTienda) {
      modalidades.add(TipoEntregaOfertaEnum.retiroTienda);
    }
    if (ofreceEnvioDomicilio) {
      modalidades.add(TipoEntregaOfertaEnum.envioDomicilio);
    }
    return modalidades;
  }

  factory OfertaLogistica.fromJson(Map<String, dynamic> json) {
    final retiroJson = json['retiro_tienda'];
    final envioJson = json['envio_domicilio'];

    return OfertaLogistica(
      retiroTienda: retiroJson is Map<String, dynamic>
          ? OfertaEntrega.fromJson(retiroJson)
          : null,
      envioDomicilio: envioJson is Map<String, dynamic>
          ? OfertaEntrega.fromJson(envioJson)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    if (retiroTienda != null)
      'retiro_tienda': <String, dynamic>{
        if (retiroTienda!.tiempoEstimadoMinutos != null)
          'tiempo_estimado_minutos': retiroTienda!.tiempoEstimadoMinutos,
      },
    if (envioDomicilio != null)
      'envio_domicilio': {
        if (envioDomicilio!.tiempoEstimadoMinutos != null)
          'tiempo_estimado_minutos': envioDomicilio!.tiempoEstimadoMinutos,
        'recargo': envioDomicilio!.recargo,
      },
  };
}

class OfferReadiness {
  final bool tieneCuentaBancaria;
  final bool localConCoordenadas;
  final bool puedeOfertar;

  const OfferReadiness({
    required this.tieneCuentaBancaria,
    required this.localConCoordenadas,
    required this.puedeOfertar,
  });

  factory OfferReadiness.fromJson(Map<String, dynamic> json) {
    return OfferReadiness(
      tieneCuentaBancaria: json['tiene_cuenta_bancaria'] as bool? ?? false,
      localConCoordenadas: json['local_con_coordenadas'] as bool? ?? false,
      puedeOfertar: json['puede_ofertar'] as bool? ?? false,
    );
  }
}

/// Distancia estimada entre el local del proveedor y el cliente, ANTES de
/// crear la oferta -- para que el proveedor decida el costo de envío con
/// ese dato a la vista en vez de a ciegas. `distanciaKm` viene null si
/// falta alguna coordenada (solicitud sin ubicación, local sin dirección
/// activa); no es un error, hay que ocultar el dato en vez de mostrar 0.
class DistanciaEstimada {
  final double? distanciaKm;
  final String? modoCalculo;

  const DistanciaEstimada({this.distanciaKm, this.modoCalculo});

  factory DistanciaEstimada.fromJson(Map<String, dynamic> json) {
    return DistanciaEstimada(
      distanciaKm: (json['distancia_km'] as num?)?.toDouble(),
      modoCalculo: json['modo_calculo'] as String?,
    );
  }
}

class OfertaAcceptRequest {
  final TipoEntregaOfertaEnum tipoEntrega;

  const OfertaAcceptRequest({required this.tipoEntrega});

  Map<String, dynamic> toJson() => {'tipo_entrega': tipoEntrega.value};
}

class OfertaCreateRequest {
  final int solicitudId;
  final int proveedorId;
  final int localId;
  final String descripcion;
  final double subtotalProductos;
  final OfertaLogistica logistica;
  final bool aceptaPagoLocal;
  final bool aceptaTransferencia;

  final List<String> imagenesBase64;

  /// Evidencia alternativa a la foto: descripción libre y/o proforma en
  /// PDF (base64). Las tres son acumulables; el backend exige al menos una.
  final String? descripcionEvidencia;
  final String? proformaPdfBase64;
  final String? proformaNombreArchivo;
  final EstadoOfertaEnum estado;
  final List<DetalleOferta> detalles;

  const OfertaCreateRequest({
    required this.solicitudId,
    required this.proveedorId,
    required this.localId,
    required this.descripcion,
    required this.subtotalProductos,
    required this.logistica,
    required this.aceptaPagoLocal,
    required this.aceptaTransferencia,
    this.imagenesBase64 = const [],
    this.descripcionEvidencia,
    this.proformaPdfBase64,
    this.proformaNombreArchivo,
    this.estado = EstadoOfertaEnum.activo,
    this.detalles = const [],
  });

  Map<String, dynamic> toJson() => {
    'solicitud_id': solicitudId,
    'proveedor_id': proveedorId,
    'local_id': localId,
    'descripcion': descripcion,
    'subtotal_productos': subtotalProductos,
    'logistica': logistica.toJson(),
    'acepta_pago_local': aceptaPagoLocal,
    'acepta_transferencia': aceptaTransferencia,
    'imagenes_base64': imagenesBase64,
    if (descripcionEvidencia != null)
      'descripcion_evidencia': descripcionEvidencia,
    if (proformaPdfBase64 != null) 'proforma_pdf_base64': proformaPdfBase64,
    if (proformaNombreArchivo != null)
      'proforma_nombre_archivo': proformaNombreArchivo,
    'estado': estado.value,
    'detalles': detalles.map((d) => d.toJson()).toList(),
  };
}

class OfertaUpdateRequest {
  final String? descripcion;
  final double? subtotalProductos;
  final OfertaLogistica? logistica;
  final bool? aceptaPagoLocal;
  final bool? aceptaTransferencia;

  /// Reemplaza por completo las fotos. `null` las deja como están.
  final List<String>? imagenesBase64;

  /// `null` = sin cambios, `''` = borra el texto/quita la proforma, valor
  /// no vacío = reemplaza.
  final String? descripcionEvidencia;
  final String? proformaPdfBase64;
  final String? proformaNombreArchivo;
  final EstadoOfertaEnum? estado;
  final List<DetalleOferta>? detalles;

  const OfertaUpdateRequest({
    this.descripcion,
    this.subtotalProductos,
    this.logistica,
    this.aceptaPagoLocal,
    this.aceptaTransferencia,
    this.imagenesBase64,
    this.descripcionEvidencia,
    this.proformaPdfBase64,
    this.proformaNombreArchivo,
    this.estado,
    this.detalles,
  });

  Map<String, dynamic> toJson() => {
    if (descripcion != null) 'descripcion': descripcion,
    if (subtotalProductos != null) 'subtotal_productos': subtotalProductos,
    if (logistica != null) 'logistica': logistica!.toJson(),
    if (aceptaPagoLocal != null) 'acepta_pago_local': aceptaPagoLocal,
    if (aceptaTransferencia != null)
      'acepta_transferencia': aceptaTransferencia,
    if (imagenesBase64 != null) 'imagenes_base64': imagenesBase64,
    if (descripcionEvidencia != null)
      'descripcion_evidencia': descripcionEvidencia,
    if (proformaPdfBase64 != null) 'proforma_pdf_base64': proformaPdfBase64,
    if (proformaNombreArchivo != null)
      'proforma_nombre_archivo': proformaNombreArchivo,
    if (estado != null) 'estado': estado!.value,
    if (detalles != null) 'detalles': detalles!.map((d) => d.toJson()).toList(),
  };

  bool get hasUpdates =>
      descripcion != null ||
      subtotalProductos != null ||
      logistica != null ||
      aceptaPagoLocal != null ||
      aceptaTransferencia != null ||
      imagenesBase64 != null ||
      descripcionEvidencia != null ||
      proformaPdfBase64 != null ||
      estado != null ||
      detalles != null;
}

abstract class _OfertaBase {
  int get id;
  int get solicitudId;
  int get proveedorId;
  int get localId;
  String get descripcion;
  double get subtotalProductos;
  double get totalMinimo;
  double? get totalFinal;
  TipoEntregaOfertaEnum? get tipoEntregaSeleccionado;
  OfertaLogistica get logistica;
  EstadoOfertaEnum get estado;
  bool get aceptaPagoLocal;
  bool get aceptaTransferencia;

  double get montoMostrado => totalFinal ?? totalMinimo;
  bool get estaAceptada => estado == EstadoOfertaEnum.aceptada;
  double get total => montoMostrado;
  bool get soloPagoLocal => aceptaPagoLocal && !aceptaTransferencia;

  OfertaEntrega? get entregaSeleccionada {
    switch (tipoEntregaSeleccionado) {
      case TipoEntregaOfertaEnum.retiroTienda:
        return logistica.retiroTienda;
      case TipoEntregaOfertaEnum.envioDomicilio:
        return logistica.envioDomicilio;
      case null:
        return null;
    }
  }

  List<TipoEntregaOfertaEnum> get modalidadesDisponibles =>
      logistica.modalidadesDisponibles;
}

class OfertaResponse extends _OfertaBase {
  @override
  final int id;
  @override
  final int solicitudId;
  @override
  final int proveedorId;
  @override
  final int localId;
  @override
  final String descripcion;
  @override
  final double subtotalProductos;
  @override
  final double totalMinimo;
  @override
  final double? totalFinal;
  @override
  final TipoEntregaOfertaEnum? tipoEntregaSeleccionado;
  @override
  final OfertaLogistica logistica;
  @override
  final bool aceptaPagoLocal;
  @override
  final bool aceptaTransferencia;
  final String? imagenId;

  /// Todas las fotos, en orden. `imagenId` es la primera de esta lista.
  final List<String> imagenesIds;

  /// `tieneProforma` no trae el PDF: se descarga aparte con
  /// `OfertaService.getOfferProformaBytes`.
  final String? descripcionEvidencia;
  final bool tieneProforma;
  final DateTime? fechaAceptacion;

  /// Hasta cuándo el proveedor tiene para confirmar el pedido.
  final DateTime? fechaVencimientoConfirmacion;

  /// Hasta cuándo el cliente tiene para pagarlo, una vez confirmado.
  final DateTime? fechaVencimientoReserva;
  @override
  final EstadoOfertaEnum estado;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<DetalleOferta> detalles;
  final double? distanciaConduccionKm;
  final String? modoCalculoDistancia;

  OfertaResponse({
    required this.id,
    required this.solicitudId,
    required this.proveedorId,
    required this.localId,
    required this.descripcion,
    required this.subtotalProductos,
    required this.totalMinimo,
    this.totalFinal,
    this.tipoEntregaSeleccionado,
    required this.logistica,
    required this.aceptaPagoLocal,
    required this.aceptaTransferencia,
    this.imagenId,
    this.imagenesIds = const [],
    this.descripcionEvidencia,
    this.tieneProforma = false,
    this.fechaAceptacion,
    this.fechaVencimientoConfirmacion,
    this.fechaVencimientoReserva,
    required this.estado,
    required this.createdAt,
    required this.updatedAt,
    this.detalles = const [],
    this.distanciaConduccionKm,
    this.modoCalculoDistancia,
  });

  factory OfertaResponse.fromJson(Map<String, dynamic> json) {
    final detallesJson = json['detalles'] as List<dynamic>? ?? [];
    return OfertaResponse(
      id: _JsonParser.parseInt(json['id']),
      solicitudId: _JsonParser.parseInt(json['solicitud_id']),
      proveedorId: _JsonParser.parseInt(json['proveedor_id']),
      localId: _JsonParser.parseInt(json['local_id']),
      descripcion: json['descripcion'] as String? ?? '',
      subtotalProductos: _JsonParser.parseDouble(json['subtotal_productos']),
      totalMinimo: _JsonParser.parseDouble(json['total_minimo']),
      totalFinal: _JsonParser.parseDoubleNullable(json['total_final']),
      tipoEntregaSeleccionado: json['tipo_entrega_seleccionado'] != null
          ? TipoEntregaOfertaEnum.fromString(
              json['tipo_entrega_seleccionado'] as String,
            )
          : null,
      logistica: OfertaLogistica.fromJson(
        json['logistica'] as Map<String, dynamic>? ?? const {},
      ),
      aceptaPagoLocal: json['acepta_pago_local'] as bool? ?? false,
      aceptaTransferencia: json['acepta_transferencia'] as bool? ?? true,
      imagenId: json['imagen_id'] as String?,
      imagenesIds: (json['imagenes_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      descripcionEvidencia: json['descripcion_evidencia'] as String?,
      tieneProforma: json['tiene_proforma'] as bool? ?? false,
      fechaAceptacion: json['fecha_aceptacion'] != null
          ? DateTime.parse(json['fecha_aceptacion'] as String)
          : null,
      fechaVencimientoConfirmacion:
          json['fecha_vencimiento_confirmacion'] != null
          ? DateTime.parse(json['fecha_vencimiento_confirmacion'] as String)
          : null,
      fechaVencimientoReserva: json['fecha_vencimiento_reserva'] != null
          ? DateTime.parse(json['fecha_vencimiento_reserva'] as String)
          : null,
      estado: EstadoOfertaEnum.fromString(
        json['estado'] as String? ?? 'ACTIVO',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      detalles: detallesJson
          .map((d) => DetalleOferta.fromJson(d as Map<String, dynamic>))
          .toList(),
      distanciaConduccionKm: _JsonParser.parseDoubleNullable(
        json['distancia_conduccion_km'],
      ),
      modoCalculoDistancia: json['modo_calculo_distancia'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'solicitud_id': solicitudId,
    'proveedor_id': proveedorId,
    'local_id': localId,
    'descripcion': descripcion,
    'subtotal_productos': subtotalProductos,
    'total_minimo': totalMinimo,
    'total_final': totalFinal,
    'tipo_entrega_seleccionado': tipoEntregaSeleccionado?.value,
    'logistica': logistica.toJson(),
    'acepta_pago_local': aceptaPagoLocal,
    'acepta_transferencia': aceptaTransferencia,
    'imagen_id': imagenId,
    'imagenes_ids': imagenesIds,
    'descripcion_evidencia': descripcionEvidencia,
    'tiene_proforma': tieneProforma,
    'fecha_aceptacion': fechaAceptacion?.toIso8601String(),
    'estado': estado.value,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'detalles': detalles.map((d) => d.toJson()).toList(),
    'distancia_conduccion_km': distanciaConduccionKm,
    'modo_calculo_distancia': modoCalculoDistancia,
  };

  OfertaResponse copyWith({
    int? id,
    int? solicitudId,
    int? proveedorId,
    int? localId,
    String? descripcion,
    double? subtotalProductos,
    double? totalMinimo,
    double? totalFinal,
    TipoEntregaOfertaEnum? tipoEntregaSeleccionado,
    OfertaLogistica? logistica,
    bool? aceptaPagoLocal,
    bool? aceptaTransferencia,
    String? imagenId,
    List<String>? imagenesIds,
    String? descripcionEvidencia,
    bool? tieneProforma,
    DateTime? fechaAceptacion,
    EstadoOfertaEnum? estado,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<DetalleOferta>? detalles,
    double? distanciaConduccionKm,
    String? modoCalculoDistancia,
  }) {
    return OfertaResponse(
      id: id ?? this.id,
      solicitudId: solicitudId ?? this.solicitudId,
      proveedorId: proveedorId ?? this.proveedorId,
      localId: localId ?? this.localId,
      descripcion: descripcion ?? this.descripcion,
      subtotalProductos: subtotalProductos ?? this.subtotalProductos,
      totalMinimo: totalMinimo ?? this.totalMinimo,
      totalFinal: totalFinal ?? this.totalFinal,
      tipoEntregaSeleccionado:
          tipoEntregaSeleccionado ?? this.tipoEntregaSeleccionado,
      logistica: logistica ?? this.logistica,
      aceptaPagoLocal: aceptaPagoLocal ?? this.aceptaPagoLocal,
      aceptaTransferencia: aceptaTransferencia ?? this.aceptaTransferencia,
      imagenId: imagenId ?? this.imagenId,
      imagenesIds: imagenesIds ?? this.imagenesIds,
      descripcionEvidencia: descripcionEvidencia ?? this.descripcionEvidencia,
      tieneProforma: tieneProforma ?? this.tieneProforma,
      fechaAceptacion: fechaAceptacion ?? this.fechaAceptacion,
      estado: estado ?? this.estado,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      detalles: detalles ?? this.detalles,
      distanciaConduccionKm:
          distanciaConduccionKm ?? this.distanciaConduccionKm,
      modoCalculoDistancia: modoCalculoDistancia ?? this.modoCalculoDistancia,
    );
  }
}

class OfertaListItem extends _OfertaBase {
  @override
  final int id;
  @override
  final int solicitudId;
  @override
  final int proveedorId;
  @override
  final int localId;
  @override
  final String descripcion;
  @override
  final double subtotalProductos;
  @override
  final double totalMinimo;
  @override
  final double? totalFinal;
  @override
  final TipoEntregaOfertaEnum? tipoEntregaSeleccionado;
  @override
  final OfertaLogistica logistica;
  @override
  final bool aceptaPagoLocal;
  @override
  final bool aceptaTransferencia;
  final String? imagenId;

  final List<String> imagenesIds;
  final String? descripcionEvidencia;
  final bool tieneProforma;
  final DateTime? fechaAceptacion;
  final DateTime? fechaVencimientoConfirmacion;
  final DateTime? fechaVencimientoReserva;
  @override
  final EstadoOfertaEnum estado;
  final DateTime createdAt;
  final DateTime updatedAt;
  final double? distanciaConduccionKm;
  final String? modoCalculoDistancia;

  OfertaListItem({
    required this.id,
    required this.solicitudId,
    required this.proveedorId,
    required this.localId,
    required this.descripcion,
    required this.subtotalProductos,
    required this.totalMinimo,
    this.totalFinal,
    this.tipoEntregaSeleccionado,
    required this.logistica,
    required this.aceptaPagoLocal,
    required this.aceptaTransferencia,
    this.imagenId,
    this.imagenesIds = const [],
    this.descripcionEvidencia,
    this.tieneProforma = false,
    this.fechaAceptacion,
    this.fechaVencimientoConfirmacion,
    this.fechaVencimientoReserva,
    required this.estado,
    required this.createdAt,
    required this.updatedAt,
    this.distanciaConduccionKm,
    this.modoCalculoDistancia,
  });

  factory OfertaListItem.fromJson(Map<String, dynamic> json) {
    return OfertaListItem(
      id: _JsonParser.parseInt(json['id']),
      solicitudId: _JsonParser.parseInt(json['solicitud_id']),
      proveedorId: _JsonParser.parseInt(json['proveedor_id']),
      localId: _JsonParser.parseInt(json['local_id']),
      descripcion: json['descripcion'] as String? ?? '',
      subtotalProductos: _JsonParser.parseDouble(json['subtotal_productos']),
      totalMinimo: _JsonParser.parseDouble(json['total_minimo']),
      totalFinal: _JsonParser.parseDoubleNullable(json['total_final']),
      tipoEntregaSeleccionado: json['tipo_entrega_seleccionado'] != null
          ? TipoEntregaOfertaEnum.fromString(
              json['tipo_entrega_seleccionado'] as String,
            )
          : null,
      logistica: OfertaLogistica.fromJson(
        json['logistica'] as Map<String, dynamic>? ?? const {},
      ),
      aceptaPagoLocal: json['acepta_pago_local'] as bool? ?? false,
      aceptaTransferencia: json['acepta_transferencia'] as bool? ?? true,
      imagenId: json['imagen_id'] as String?,
      imagenesIds: (json['imagenes_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      descripcionEvidencia: json['descripcion_evidencia'] as String?,
      tieneProforma: json['tiene_proforma'] as bool? ?? false,
      fechaAceptacion: json['fecha_aceptacion'] != null
          ? DateTime.parse(json['fecha_aceptacion'] as String)
          : null,
      fechaVencimientoConfirmacion:
          json['fecha_vencimiento_confirmacion'] != null
          ? DateTime.parse(json['fecha_vencimiento_confirmacion'] as String)
          : null,
      fechaVencimientoReserva: json['fecha_vencimiento_reserva'] != null
          ? DateTime.parse(json['fecha_vencimiento_reserva'] as String)
          : null,
      estado: EstadoOfertaEnum.fromString(
        json['estado'] as String? ?? 'ACTIVO',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      distanciaConduccionKm: _JsonParser.parseDoubleNullable(
        json['distancia_conduccion_km'],
      ),
      modoCalculoDistancia: json['modo_calculo_distancia'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'solicitud_id': solicitudId,
    'proveedor_id': proveedorId,
    'local_id': localId,
    'descripcion': descripcion,
    'subtotal_productos': subtotalProductos,
    'total_minimo': totalMinimo,
    'total_final': totalFinal,
    'tipo_entrega_seleccionado': tipoEntregaSeleccionado?.value,
    'logistica': logistica.toJson(),
    'acepta_pago_local': aceptaPagoLocal,
    'acepta_transferencia': aceptaTransferencia,
    'imagen_id': imagenId,
    'imagenes_ids': imagenesIds,
    'descripcion_evidencia': descripcionEvidencia,
    'tiene_proforma': tieneProforma,
    'fecha_aceptacion': fechaAceptacion?.toIso8601String(),
    'estado': estado.value,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'distancia_conduccion_km': distanciaConduccionKm,
    'modo_calculo_distancia': modoCalculoDistancia,
  };
}

class ProveedorInfo {
  final int id;
  final int usuarioId;
  final String? nombreComercial;
  final String? razonSocial;
  final String? fotoPerfilId;
  final double? calificacionPromedio;
  final int calificacionTotal;

  /// Porcentaje de pedidos que el negocio llevó a buen término. Null
  /// mientras no tenga historia suficiente para que el dato signifique algo.
  final int? cumplimientoPorcentaje;
  final int cumplimientoPedidos;

  /// Si el negocio confirma a mano, aceptar no habilita el pago: el
  /// pedido queda esperando su confirmación.
  final bool confirmaManualmente;

  const ProveedorInfo({
    required this.id,
    required this.usuarioId,
    this.nombreComercial,
    this.razonSocial,
    this.fotoPerfilId,
    this.calificacionPromedio,
    this.calificacionTotal = 0,
    this.cumplimientoPorcentaje,
    this.cumplimientoPedidos = 0,
    this.confirmaManualmente = false,
  });

  factory ProveedorInfo.fromJson(Map<String, dynamic> json) {
    return ProveedorInfo(
      id: _JsonParser.parseInt(json['id']),
      usuarioId: _JsonParser.parseInt(json['usuario_id']),
      nombreComercial: json['nombre_comercial'] as String?,
      razonSocial: json['razon_social'] as String?,
      fotoPerfilId: json['foto_perfil_id'] as String?,
      calificacionPromedio: (json['calificacion_promedio'] as num?)?.toDouble(),
      calificacionTotal: json['calificacion_total'] as int? ?? 0,
      cumplimientoPorcentaje: (json['cumplimiento_porcentaje'] as num?)
          ?.toInt(),
      cumplimientoPedidos: json['cumplimiento_pedidos'] as int? ?? 0,
      confirmaManualmente: json['confirma_manualmente'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'usuario_id': usuarioId,
    'nombre_comercial': nombreComercial,
    'razon_social': razonSocial,
    'foto_perfil_id': fotoPerfilId,
    'calificacion_promedio': calificacionPromedio,
    'calificacion_total': calificacionTotal,
  };
}

class LocalInfo {
  final int id;
  final String? nombreLocal;
  final String? direccionResumida;
  final double? latitud;
  final double? longitud;
  final String? avenidaPrincipal;
  final String? avenidaSecundaria;
  final String? numeroCasa;
  final String? referencia;
  final String? detalles;

  const LocalInfo({
    required this.id,
    this.nombreLocal,
    this.direccionResumida,
    this.latitud,
    this.longitud,
    this.avenidaPrincipal,
    this.avenidaSecundaria,
    this.numeroCasa,
    this.referencia,
    this.detalles,
  });

  factory LocalInfo.fromJson(Map<String, dynamic> json) {
    return LocalInfo(
      id: _JsonParser.parseInt(json['id']),
      nombreLocal: json['nombre_local'] as String?,
      direccionResumida: json['direccion_resumida'] as String?,
      latitud: _JsonParser.parseDoubleNullable(json['latitud']),
      longitud: _JsonParser.parseDoubleNullable(json['longitud']),
      avenidaPrincipal: json['avenida_principal'] as String?,
      avenidaSecundaria: json['avenida_secundaria'] as String?,
      numeroCasa: json['numero_casa'] as String?,
      referencia: json['referencia'] as String?,
      detalles: json['detalles'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'nombre_local': nombreLocal,
    'direccion_resumida': direccionResumida,
    'latitud': latitud,
    'longitud': longitud,
    'avenida_principal': avenidaPrincipal,
    'avenida_secundaria': avenidaSecundaria,
    'numero_casa': numeroCasa,
    'referencia': referencia,
    'detalles': detalles,
  };
}

class OfertaOrdenada extends _OfertaBase {
  @override
  final int id;
  @override
  final int solicitudId;
  @override
  final int proveedorId;
  @override
  final int localId;
  @override
  final String descripcion;
  @override
  final double subtotalProductos;
  @override
  final double totalMinimo;
  @override
  final double? totalFinal;
  @override
  final TipoEntregaOfertaEnum? tipoEntregaSeleccionado;
  @override
  final OfertaLogistica logistica;
  @override
  final bool aceptaPagoLocal;
  @override
  final bool aceptaTransferencia;
  final String? imagenId;

  final List<String> imagenesIds;
  final String? descripcionEvidencia;
  final bool tieneProforma;
  final DateTime? fechaAceptacion;
  @override
  final EstadoOfertaEnum estado;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<DetalleOferta> detalles;
  final double? distanciaConduccionKm;
  final String? modoCalculoDistancia; // 'google_driving' | 'haversine'
  final double? scorePonderado;
  final ProveedorInfo? proveedor;
  final LocalInfo? local;
  final DateTime? solicitudFechaExpiracion;
  final bool precioVisible;

  OfertaOrdenada({
    required this.id,
    required this.solicitudId,
    required this.proveedorId,
    required this.localId,
    required this.descripcion,
    required this.subtotalProductos,
    required this.totalMinimo,
    this.totalFinal,
    this.tipoEntregaSeleccionado,
    required this.logistica,
    required this.aceptaPagoLocal,
    required this.aceptaTransferencia,
    this.imagenId,
    this.imagenesIds = const [],
    this.descripcionEvidencia,
    this.tieneProforma = false,
    this.fechaAceptacion,
    required this.estado,
    required this.createdAt,
    required this.updatedAt,
    this.detalles = const [],
    this.distanciaConduccionKm,
    this.modoCalculoDistancia,
    this.scorePonderado,
    this.proveedor,
    this.local,
    this.solicitudFechaExpiracion,
    this.precioVisible = true,
  });

  factory OfertaOrdenada.fromJson(Map<String, dynamic> json) {
    final detallesJson = json['detalles'] as List<dynamic>? ?? [];
    return OfertaOrdenada(
      id: _JsonParser.parseInt(json['id']),
      solicitudId: _JsonParser.parseInt(json['solicitud_id']),
      proveedorId: _JsonParser.parseInt(json['proveedor_id']),
      localId: _JsonParser.parseInt(json['local_id']),
      descripcion: json['descripcion'] as String? ?? '',
      subtotalProductos: _JsonParser.parseDouble(json['subtotal_productos']),
      totalMinimo: _JsonParser.parseDouble(json['total_minimo']),
      totalFinal: _JsonParser.parseDoubleNullable(json['total_final']),
      tipoEntregaSeleccionado: json['tipo_entrega_seleccionado'] != null
          ? TipoEntregaOfertaEnum.fromString(
              json['tipo_entrega_seleccionado'] as String,
            )
          : null,
      logistica: OfertaLogistica.fromJson(
        json['logistica'] as Map<String, dynamic>? ?? const {},
      ),
      aceptaPagoLocal: json['acepta_pago_local'] as bool? ?? false,
      aceptaTransferencia: json['acepta_transferencia'] as bool? ?? true,
      imagenId: json['imagen_id'] as String?,
      imagenesIds: (json['imagenes_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      descripcionEvidencia: json['descripcion_evidencia'] as String?,
      tieneProforma: json['tiene_proforma'] as bool? ?? false,
      fechaAceptacion: json['fecha_aceptacion'] != null
          ? DateTime.parse(json['fecha_aceptacion'] as String)
          : null,
      estado: EstadoOfertaEnum.fromString(
        json['estado'] as String? ?? 'ACTIVO',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      detalles: detallesJson
          .map((d) => DetalleOferta.fromJson(d as Map<String, dynamic>))
          .toList(),
      distanciaConduccionKm: _JsonParser.parseDoubleNullable(
        json['distancia_conduccion_km'],
      ),
      modoCalculoDistancia: json['modo_calculo_distancia'] as String?,
      scorePonderado: _JsonParser.parseDoubleNullable(json['score_ponderado']),
      proveedor: json['proveedor'] != null
          ? ProveedorInfo.fromJson(json['proveedor'] as Map<String, dynamic>)
          : null,
      local: json['local'] != null
          ? LocalInfo.fromJson(json['local'] as Map<String, dynamic>)
          : null,
      solicitudFechaExpiracion: json['solicitud_fecha_expiracion'] != null
          ? DateTime.parse(json['solicitud_fecha_expiracion'] as String)
          : null,
      precioVisible: json['precio_visible'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'solicitud_id': solicitudId,
    'proveedor_id': proveedorId,
    'local_id': localId,
    'descripcion': descripcion,
    'subtotal_productos': subtotalProductos,
    'total_minimo': totalMinimo,
    'total_final': totalFinal,
    'precio_visible': precioVisible,
    'tipo_entrega_seleccionado': tipoEntregaSeleccionado?.value,
    'logistica': logistica.toJson(),
    'acepta_pago_local': aceptaPagoLocal,
    'acepta_transferencia': aceptaTransferencia,
    'imagen_id': imagenId,
    'imagenes_ids': imagenesIds,
    'descripcion_evidencia': descripcionEvidencia,
    'tiene_proforma': tieneProforma,
    'fecha_aceptacion': fechaAceptacion?.toIso8601String(),
    'estado': estado.value,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'detalles': detalles.map((d) => d.toJson()).toList(),
    'distancia_conduccion_km': distanciaConduccionKm,
    'modo_calculo_distancia': modoCalculoDistancia,
    'score_ponderado': scorePonderado,
    'proveedor': proveedor?.toJson(),
    'local': local?.toJson(),
  };
}

class PaginatedOfertasResponse {
  final List<OfertaListItem> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  const PaginatedOfertasResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  factory PaginatedOfertasResponse.fromJson(Map<String, dynamic> json) {
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    return PaginatedOfertasResponse(
      items: itemsJson
          .map((item) => OfertaListItem.fromJson(item as Map<String, dynamic>))
          .toList(),
      page: _JsonParser.parseInt(json['page']),
      limit: _JsonParser.parseInt(json['limit']),
      total: _JsonParser.parseInt(json['total']),
      totalPages: _JsonParser.parseInt(json['total_pages']),
    );
  }

  Map<String, dynamic> toJson() => {
    'items': items.map((item) => item.toJson()).toList(),
    'page': page,
    'limit': limit,
    'total': total,
    'total_pages': totalPages,
  };
}

class OfertasOrdenadasResponse {
  final List<OfertaOrdenada> ofertas;
  final int totalOfertas;
  final int solicitudId;

  const OfertasOrdenadasResponse({
    required this.ofertas,
    required this.totalOfertas,
    required this.solicitudId,
  });

  factory OfertasOrdenadasResponse.fromJson(Map<String, dynamic> json) {
    final ofertasJson = json['ofertas'] as List<dynamic>? ?? [];
    return OfertasOrdenadasResponse(
      ofertas: ofertasJson
          .map((o) => OfertaOrdenada.fromJson(o as Map<String, dynamic>))
          .toList(),
      totalOfertas: _JsonParser.parseInt(json['total_ofertas']),
      solicitudId: _JsonParser.parseInt(json['solicitud_id']),
    );
  }

  Map<String, dynamic> toJson() => {
    'ofertas': ofertas.map((o) => o.toJson()).toList(),
    'total_ofertas': totalOfertas,
    'solicitud_id': solicitudId,
  };
}

enum OrdenOfertas {
  mejorPrecio('mejor_precio'),
  masCercano('mas_cercano'),
  recomendado('recomendado'),
  mejorTiempo('mejor_tiempo');

  const OrdenOfertas(this.value);
  final String value;
}

enum ModalidadEntrega {
  todas('todas'),
  domicilio('domicilio'),
  retiroLocal('retiro_local');

  const ModalidadEntrega(this.value);
  final String value;
}

class OfertasOrdenadasPaginadasResponse {
  final List<OfertaOrdenada> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;
  final int solicitudId;
  final OrdenOfertas orden;
  final ModalidadEntrega modalidad;

  const OfertasOrdenadasPaginadasResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
    required this.solicitudId,
    required this.orden,
    required this.modalidad,
  });

  bool get hasMore => page < totalPages;

  factory OfertasOrdenadasPaginadasResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    final ordenStr = json['orden'] as String? ?? 'mejor_precio';
    final modalidadStr = json['modalidad'] as String? ?? 'todas';
    return OfertasOrdenadasPaginadasResponse(
      items: itemsJson
          .map((o) => OfertaOrdenada.fromJson(o as Map<String, dynamic>))
          .toList(),
      page: _JsonParser.parseInt(json['page']),
      limit: _JsonParser.parseInt(json['limit']),
      total: _JsonParser.parseInt(json['total']),
      totalPages: _JsonParser.parseInt(json['total_pages']),
      solicitudId: _JsonParser.parseInt(json['solicitud_id']),
      orden: OrdenOfertas.values.firstWhere(
        (e) => e.value == ordenStr,
        orElse: () => OrdenOfertas.mejorPrecio,
      ),
      modalidad: ModalidadEntrega.values.firstWhere(
        (e) => e.value == modalidadStr,
        orElse: () => ModalidadEntrega.todas,
      ),
    );
  }
}
