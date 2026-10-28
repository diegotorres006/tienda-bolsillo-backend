import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';

class SectorSimple {
  final int id;
  final String nombre;

  const SectorSimple({required this.id, required this.nombre});

  factory SectorSimple.fromJson(Map<String, dynamic> json) {
    return SectorSimple(
      id: SolicitudResponse._parseInt(json['id']),
      nombre: json['nombre'] as String? ?? '',
    );
  }
}

class CategoriaOption {
  final int id;
  final int sectorId;
  final String nombre;
  final String? descripcion;
  final String estado;
  final SectorSimple? sector;

  const CategoriaOption({
    required this.id,
    required this.sectorId,
    required this.nombre,
    this.descripcion,
    required this.estado,
    this.sector,
  });

  String get sectorNombre => (sector?.nombre ?? '').trim().toUpperCase();

  bool get esProducto => sectorNombre == 'PRODUCTOS';

  bool get esServicio => sectorNombre == 'SERVICIOS';

  factory CategoriaOption.fromJson(Map<String, dynamic> json) {
    final sectorJson = json['sector'];
    return CategoriaOption(
      id: SolicitudResponse._parseInt(json['id']),
      sectorId: SolicitudResponse._parseInt(json['sector_id']),
      nombre: json['nombre'] as String? ?? '',
      descripcion: json['descripcion'] as String?,
      estado: json['estado'] as String? ?? 'ACTIVO',
      sector: sectorJson is Map<String, dynamic>
          ? SectorSimple.fromJson(sectorJson)
          : null,
    );
  }
}

class SolicitudCreateRequest {
  final String descripcion;

  /// Fotos en base64, en el orden que eligió el cliente.
  final List<String> fotosBase64;
  final double latitud;
  final double longitud;
  final TipoSolicitudEnum tipoSolicitud;
  final List<int> categoriaIds;
  final String? categoriaOtro;

  final String referenciaEntrega;
  final String? callePrincipal;
  final String? calleSecundaria;
  final String? numeroCasa;
  final double? radioBusquedaKm;
  final String? fechaExpiracion;
  final int? clienteDireccionId;

  /// El cliente ya vio el aviso de que no hay negocios cerca y quiere
  /// publicar igual.
  final bool confirmarSinCobertura;

  const SolicitudCreateRequest({
    required this.descripcion,
    this.fotosBase64 = const [],
    required this.latitud,
    required this.longitud,
    required this.referenciaEntrega,
    this.callePrincipal,
    this.calleSecundaria,
    this.numeroCasa,
    required this.tipoSolicitud,
    required this.categoriaIds,
    this.categoriaOtro,
    this.radioBusquedaKm,
    this.fechaExpiracion,
    this.clienteDireccionId,
    this.confirmarSinCobertura = false,
  });

  Map<String, dynamic> toJson() => {
    'descripcion': descripcion,
    'fotos_base64': fotosBase64,
    'latitud': latitud,
    'longitud': longitud,
    'referencia_entrega': referenciaEntrega,
    if (callePrincipal != null) 'calle_principal': callePrincipal,
    if (calleSecundaria != null) 'calle_secundaria': calleSecundaria,
    if (numeroCasa != null) 'numero_casa': numeroCasa,
    'tipo_solicitud': tipoSolicitud.value,
    'categoria_ids': categoriaIds,
    if (categoriaOtro != null) 'categoria_otro': categoriaOtro,
    if (radioBusquedaKm != null) 'radio_busqueda_km': radioBusquedaKm,
    if (fechaExpiracion != null) 'fecha_expiracion': fechaExpiracion,
    'cliente_direccion_id': clienteDireccionId,
    if (confirmarSinCobertura) 'confirmar_sin_cobertura': true,
  };

  SolicitudCreateRequest copyWith({bool? confirmarSinCobertura}) =>
      SolicitudCreateRequest(
        descripcion: descripcion,
        fotosBase64: fotosBase64,
        latitud: latitud,
        longitud: longitud,
        referenciaEntrega: referenciaEntrega,
        callePrincipal: callePrincipal,
        calleSecundaria: calleSecundaria,
        numeroCasa: numeroCasa,
        tipoSolicitud: tipoSolicitud,
        categoriaIds: categoriaIds,
        categoriaOtro: categoriaOtro,
        radioBusquedaKm: radioBusquedaKm,
        fechaExpiracion: fechaExpiracion,
        clienteDireccionId: clienteDireccionId,
        confirmarSinCobertura:
            confirmarSinCobertura ?? this.confirmarSinCobertura,
      );
}

class SolicitudUpdateRequest {
  final String? descripcion;

  /// Reemplaza por completo las fotos. `null` las deja como están; una lista
  /// vacía las quita todas.
  final List<String>? fotosBase64;
  final double? latitud;
  final double? longitud;
  final String? referenciaEntrega;
  final String? callePrincipal;
  final String? calleSecundaria;
  final String? numeroCasa;
  final TipoSolicitudEnum? tipoSolicitud;
  final List<int>? categoriaIds;
  final String? categoriaOtro;
  final double? radioBusquedaKm;
  final String? fechaExpiracion;
  final int? clienteDireccionId;

  /// El cliente ya vio el aviso de que la ubicación nueva no alcanza a ningún
  /// negocio y quiere guardar igual.
  final bool confirmarSinCobertura;

  const SolicitudUpdateRequest({
    this.descripcion,
    this.fotosBase64,
    this.latitud,
    this.longitud,
    this.referenciaEntrega,
    this.callePrincipal,
    this.calleSecundaria,
    this.numeroCasa,
    this.tipoSolicitud,
    this.categoriaIds,
    this.categoriaOtro,
    this.radioBusquedaKm,
    this.fechaExpiracion,
    this.clienteDireccionId,
    this.confirmarSinCobertura = false,
  });

  Map<String, dynamic> toJson() => {
    if (descripcion != null) 'descripcion': descripcion,
    if (fotosBase64 != null) 'fotos_base64': fotosBase64,
    if (latitud != null) 'latitud': latitud,
    if (longitud != null) 'longitud': longitud,
    if (referenciaEntrega != null) 'referencia_entrega': referenciaEntrega,
    if (callePrincipal != null) 'calle_principal': callePrincipal,
    if (calleSecundaria != null) 'calle_secundaria': calleSecundaria,
    if (numeroCasa != null) 'numero_casa': numeroCasa,
    if (tipoSolicitud != null) 'tipo_solicitud': tipoSolicitud!.value,
    if (categoriaIds != null) 'categoria_ids': categoriaIds,
    if (categoriaOtro != null) 'categoria_otro': categoriaOtro,
    if (radioBusquedaKm != null) 'radio_busqueda_km': radioBusquedaKm,
    if (fechaExpiracion != null) 'fecha_expiracion': fechaExpiracion,
    // Sin este guard (el único campo de este mapa que no lo tenía), la
    // clave viajaba siempre -- incluso en null -- y el backend
    // (RequestController.update_request) usa la sola presencia de
    // "cliente_direccion_id" en el JSON (Pydantic model_fields_set) para
    // decidir si debe aplicar el cambio. Como BuscarProductoController
    // nunca precarga _direccionSeleccionada con la dirección que ya tenía
    // el pedido al entrar a editar, cualquier edición (precio, fotos,
    // descripción, lo que sea) mandaba este campo en null y borraba en
    // silencio el vínculo con la dirección guardada del cliente, aunque
    // el usuario nunca tocara esa sección.
    if (clienteDireccionId != null) 'cliente_direccion_id': clienteDireccionId,
    if (confirmarSinCobertura) 'confirmar_sin_cobertura': true,
  };

  bool get hasUpdates =>
      descripcion != null ||
      fotosBase64 != null ||
      latitud != null ||
      longitud != null ||
      referenciaEntrega != null ||
      callePrincipal != null ||
      calleSecundaria != null ||
      numeroCasa != null ||
      tipoSolicitud != null ||
      categoriaIds != null ||
      categoriaOtro != null ||
      radioBusquedaKm != null ||
      fechaExpiracion != null ||
      clienteDireccionId != null;

  SolicitudUpdateRequest copyWith({bool? confirmarSinCobertura}) =>
      SolicitudUpdateRequest(
        descripcion: descripcion,
        fotosBase64: fotosBase64,
        latitud: latitud,
        longitud: longitud,
        referenciaEntrega: referenciaEntrega,
        callePrincipal: callePrincipal,
        calleSecundaria: calleSecundaria,
        numeroCasa: numeroCasa,
        tipoSolicitud: tipoSolicitud,
        categoriaIds: categoriaIds,
        categoriaOtro: categoriaOtro,
        radioBusquedaKm: radioBusquedaKm,
        fechaExpiracion: fechaExpiracion,
        clienteDireccionId: clienteDireccionId,
        confirmarSinCobertura:
            confirmarSinCobertura ?? this.confirmarSinCobertura,
      );
}

class SolicitudResponse {
  final int id;
  final int clienteId;
  final String titulo;
  final String descripcion;
  final TipoSolicitudEnum tipoSolicitud;
  final String? imagenId;

  /// Todas las fotos, en orden. `imagenId` es la primera de esta lista.
  final List<String> imagenesIds;
  final int? categoriaId;
  final String? categoriaOtro;
  final List<CategoriaOption> categorias;
  final ClienteDireccionModel? direccionEntrega;
  final double latitud;
  final double longitud;
  final double radioBusquedaKm;
  final DateTime? fechaExpiracion;
  final EstadoSolicitudEnum estado;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? fechaCierre;

  const SolicitudResponse({
    required this.id,
    required this.clienteId,
    required this.titulo,
    required this.descripcion,
    required this.tipoSolicitud,
    this.imagenId,
    this.imagenesIds = const [],
    this.categoriaId,
    this.categoriaOtro,
    this.categorias = const [],
    this.direccionEntrega,
    required this.latitud,
    required this.longitud,
    required this.radioBusquedaKm,
    this.fechaExpiracion,
    required this.estado,
    required this.createdAt,
    required this.updatedAt,
    this.fechaCierre,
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

  factory SolicitudResponse.fromJson(Map<String, dynamic> json) {
    return SolicitudResponse(
      id: SolicitudResponse._parseInt(json['id']),
      clienteId: SolicitudResponse._parseInt(json['cliente_id']),
      titulo: json['titulo'] as String? ?? '',
      descripcion: json['descripcion'] as String? ?? '',
      tipoSolicitud: TipoSolicitudEnum.fromString(
        json['tipo_solicitud'] as String? ?? 'PRODUCTO',
      ),
      imagenId: json['imagen_id'] as String?,
      imagenesIds: (json['imagenes_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      categoriaId: json['categoria_id'] != null
          ? SolicitudResponse._parseInt(json['categoria_id'])
          : null,
      categoriaOtro: json['categoria_otro'] as String?,
      categorias: (json['categorias'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((c) => CategoriaOption.fromJson(c))
          .toList(),
      direccionEntrega: json['direccion_entrega'] != null
          ? ClienteDireccionModel.fromJson(
              json['direccion_entrega'] as Map<String, dynamic>,
            )
          : null,
      latitud: SolicitudResponse._parseDouble(json['latitud']),
      longitud: SolicitudResponse._parseDouble(json['longitud']),
      radioBusquedaKm: SolicitudResponse._parseDouble(
        json['radio_busqueda_km'],
      ),
      fechaExpiracion: json['fecha_expiracion'] != null
          ? DateTime.parse(json['fecha_expiracion'] as String)
          : null,
      estado: EstadoSolicitudEnum.fromString(
        json['estado'] as String? ?? 'ACTIVO',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      fechaCierre: json['fecha_cierre'] != null
          ? DateTime.parse(json['fecha_cierre'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'cliente_id': clienteId,
    'titulo': titulo,
    'descripcion': descripcion,
    'tipo_solicitud': tipoSolicitud.value,
    'imagen_id': imagenId,
    'imagenes_ids': imagenesIds,
    'categoria_id': categoriaId,
    'categoria_otro': categoriaOtro,
    'categorias': categorias
        .map((c) => {'id': c.id, 'sector_id': c.sectorId, 'nombre': c.nombre})
        .toList(),
    'latitud': latitud,
    'longitud': longitud,
    'radio_busqueda_km': radioBusquedaKm,
    'fecha_expiracion': fechaExpiracion?.toIso8601String(),
    'estado': estado.value,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'fecha_cierre': fechaCierre?.toIso8601String(),
  };

  SolicitudResponse copyWith({
    int? id,
    int? clienteId,
    String? titulo,
    String? descripcion,
    TipoSolicitudEnum? tipoSolicitud,
    String? imagenId,
    List<String>? imagenesIds,
    int? categoriaId,
    String? categoriaOtro,
    List<CategoriaOption>? categorias,
    ClienteDireccionModel? direccionEntrega,
    double? latitud,
    double? longitud,
    double? radioBusquedaKm,
    DateTime? fechaExpiracion,
    EstadoSolicitudEnum? estado,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? fechaCierre,
  }) {
    return SolicitudResponse(
      id: id ?? this.id,
      clienteId: clienteId ?? this.clienteId,
      titulo: titulo ?? this.titulo,
      descripcion: descripcion ?? this.descripcion,
      tipoSolicitud: tipoSolicitud ?? this.tipoSolicitud,
      imagenId: imagenId ?? this.imagenId,
      imagenesIds: imagenesIds ?? this.imagenesIds,
      categoriaId: categoriaId ?? this.categoriaId,
      categoriaOtro: categoriaOtro ?? this.categoriaOtro,
      categorias: categorias ?? this.categorias,
      direccionEntrega: direccionEntrega ?? this.direccionEntrega,
      latitud: latitud ?? this.latitud,
      longitud: longitud ?? this.longitud,
      radioBusquedaKm: radioBusquedaKm ?? this.radioBusquedaKm,
      fechaExpiracion: fechaExpiracion ?? this.fechaExpiracion,
      estado: estado ?? this.estado,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      fechaCierre: fechaCierre ?? this.fechaCierre,
    );
  }
}

class SolicitudListItem {
  final int id;
  final int? clienteId;
  final String? clienteNombre;
  final String titulo;
  final String descripcion;
  final TipoSolicitudEnum tipoSolicitud;
  final String? imagenId;

  /// Todas las fotos, en orden. `imagenId` es la primera de esta lista.
  final List<String> imagenesIds;
  final EstadoSolicitudEnum estado;
  final int cantidadOfertas;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? fechaExpiracion;

  const SolicitudListItem({
    required this.id,
    this.clienteId,
    this.clienteNombre,
    required this.titulo,
    required this.descripcion,
    required this.tipoSolicitud,
    this.imagenId,
    this.imagenesIds = const [],
    required this.estado,
    required this.cantidadOfertas,
    required this.createdAt,
    required this.updatedAt,
    this.fechaExpiracion,
  });

  factory SolicitudListItem.fromJson(Map<String, dynamic> json) {
    return SolicitudListItem(
      id: SolicitudResponse._parseInt(json['id']),
      clienteId: json['cliente_id'] != null
          ? SolicitudResponse._parseInt(json['cliente_id'])
          : null,
      clienteNombre: json['cliente_nombre'] as String?,
      titulo: json['titulo'] as String? ?? '',
      descripcion: json['descripcion'] as String? ?? '',
      tipoSolicitud: TipoSolicitudEnum.fromString(
        json['tipo_solicitud'] as String? ?? 'PRODUCTO',
      ),
      imagenId: json['imagen_id'] as String?,
      imagenesIds: (json['imagenes_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      estado: EstadoSolicitudEnum.fromString(
        json['estado'] as String? ?? 'ACTIVO',
      ),
      cantidadOfertas: SolicitudResponse._parseInt(json['cantidad_ofertas']),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      fechaExpiracion: json['fecha_expiracion'] != null
          ? DateTime.parse(json['fecha_expiracion'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'titulo': titulo,
    'descripcion': descripcion,
    'tipo_solicitud': tipoSolicitud.value,
    'imagen_id': imagenId,
    'imagenes_ids': imagenesIds,
    'estado': estado.value,
    'cantidad_ofertas': cantidadOfertas,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'fecha_expiracion': fechaExpiracion?.toIso8601String(),
  };
}

class PaginatedSolicitudesResponse {
  final List<SolicitudListItem> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  const PaginatedSolicitudesResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  factory PaginatedSolicitudesResponse.fromJson(Map<String, dynamic> json) {
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    return PaginatedSolicitudesResponse(
      items: itemsJson
          .map(
            (item) => SolicitudListItem.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
      page: SolicitudResponse._parseInt(json['page']),
      limit: SolicitudResponse._parseInt(json['limit']),
      total: SolicitudResponse._parseInt(json['total']),
      totalPages: SolicitudResponse._parseInt(json['total_pages']),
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

/// Item de oferta aceptada pendiente de pago (endpoint optimizado sin N+1)
class OfertaPendientePagoItem {
  final int solicitudId;
  final String solicitudTitulo;
  final int ofertaId;
  final int proveedorId;
  final String? nombreProveedor;
  final double montoTotal;
  final TipoEntregaOfertaEnum? tipoEntregaSeleccionado;
  final DateTime? fechaAceptacion;

  /// Hasta cuándo puede pagar antes de que la reserva se libere sola.
  final DateTime? fechaVencimientoReserva;
  final DateTime createdAt;

  const OfertaPendientePagoItem({
    required this.solicitudId,
    required this.solicitudTitulo,
    required this.ofertaId,
    required this.proveedorId,
    this.nombreProveedor,
    required this.montoTotal,
    this.tipoEntregaSeleccionado,
    this.fechaAceptacion,
    this.fechaVencimientoReserva,
    required this.createdAt,
  });

  factory OfertaPendientePagoItem.fromJson(Map<String, dynamic> json) {
    return OfertaPendientePagoItem(
      solicitudId: json['solicitud_id'] as int,
      solicitudTitulo: json['solicitud_titulo'] as String? ?? '',
      ofertaId: json['oferta_id'] as int,
      proveedorId: json['proveedor_id'] as int,
      nombreProveedor: json['nombre_proveedor'] as String?,
      montoTotal: _parseDouble(json['monto_total']),
      tipoEntregaSeleccionado: json['tipo_entrega_seleccionado'] != null
          ? TipoEntregaOfertaEnum.fromString(
              json['tipo_entrega_seleccionado'] as String,
            )
          : null,
      fechaAceptacion: json['fecha_aceptacion'] != null
          ? DateTime.parse(json['fecha_aceptacion'] as String)
          : null,
      fechaVencimientoReserva: json['fecha_vencimiento_reserva'] != null
          ? DateTime.tryParse(json['fecha_vencimiento_reserva'] as String)
          : null,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  static double _parseDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0.0;
    return 0.0;
  }

  DateTime get fecha => fechaAceptacion ?? createdAt;
}

class PaginatedOfertasPendientesPagoResponse {
  final List<OfertaPendientePagoItem> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  const PaginatedOfertasPendientesPagoResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  factory PaginatedOfertasPendientesPagoResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    return PaginatedOfertasPendientesPagoResponse(
      items: (json['items'] as List<dynamic>? ?? [])
          .map(
            (e) => OfertaPendientePagoItem.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
      page: json['page'] as int? ?? 1,
      limit: json['limit'] as int? ?? 20,
      total: json['total'] as int? ?? 0,
      totalPages: json['total_pages'] as int? ?? 0,
    );
  }
}
