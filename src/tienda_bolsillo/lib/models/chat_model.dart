library;

import 'dart:convert';

class ConversacionModel {
  final int id;
  final int ofertaId;
  final int clienteId;
  final int proveedorId;
  final String estado; // ACTIVA | BLOQUEADA
  final bool iniciadaPorCliente;
  final String miRol; // CLIENTE | PROVEEDOR
  final String proveedorNombre;
  final String clienteNombre;
  final int? proveedorUsuarioId;
  final String? ofertaDescripcion;
  final double? ofertaTotal;
  final int? solicitudId;
  final String? solicitudTitulo;
  final String? solicitudImagenId;
  final int unreadCount;
  final MensajeModel? ultimoMensaje;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ConversacionModel({
    required this.id,
    required this.ofertaId,
    required this.clienteId,
    required this.proveedorId,
    required this.estado,
    required this.iniciadaPorCliente,
    required this.miRol,
    required this.proveedorNombre,
    required this.clienteNombre,
    this.proveedorUsuarioId,
    this.ofertaDescripcion,
    this.ofertaTotal,
    this.solicitudId,
    this.solicitudTitulo,
    this.solicitudImagenId,
    required this.unreadCount,
    this.ultimoMensaje,
    this.createdAt,
    this.updatedAt,
  });

  bool get estaActiva => estado == 'ACTIVA';
  bool get estaBloqueada => estado == 'BLOQUEADA';

  String get nombreInterlocutor =>
      miRol == 'CLIENTE' ? proveedorNombre : clienteNombre;

  factory ConversacionModel.fromJson(Map<String, dynamic> j) {
    return ConversacionModel(
      id: j['id'] as int,
      ofertaId: j['oferta_id'] as int,
      clienteId: j['cliente_id'] as int,
      proveedorId: j['proveedor_id'] as int,
      estado: j['estado'] as String? ?? 'ACTIVA',
      iniciadaPorCliente: j['iniciada_por_cliente'] as bool? ?? false,
      miRol: j['mi_rol'] as String? ?? 'CLIENTE',
      proveedorNombre: j['proveedor_nombre'] as String? ?? 'Negocio',
      clienteNombre: j['cliente_nombre'] as String? ?? 'Cliente',
      proveedorUsuarioId: j['proveedor_usuario_id'] as int?,
      ofertaDescripcion: j['oferta_descripcion'] as String?,
      ofertaTotal: (j['oferta_total'] as num?)?.toDouble(),
      solicitudId: j['solicitud_id'] as int?,
      solicitudTitulo: j['solicitud_titulo'] as String?,
      solicitudImagenId: j['solicitud_imagen_id'] as String?,
      unreadCount: j['unread_count'] as int? ?? 0,
      ultimoMensaje: j['ultimo_mensaje'] != null
          ? MensajeModel.fromJson(j['ultimo_mensaje'] as Map<String, dynamic>)
          : null,
      createdAt: j['created_at'] != null
          ? DateTime.tryParse(j['created_at'] as String)
          : null,
      updatedAt: j['updated_at'] != null
          ? DateTime.tryParse(j['updated_at'] as String)
          : null,
    );
  }

  ConversacionModel copyWith({
    int? unreadCount,
    MensajeModel? ultimoMensaje,
    String? estado,
    DateTime? updatedAt,
  }) {
    return ConversacionModel(
      id: id,
      ofertaId: ofertaId,
      clienteId: clienteId,
      proveedorId: proveedorId,
      estado: estado ?? this.estado,
      iniciadaPorCliente: iniciadaPorCliente,
      miRol: miRol,
      proveedorNombre: proveedorNombre,
      clienteNombre: clienteNombre,
      proveedorUsuarioId: proveedorUsuarioId,
      ofertaDescripcion: ofertaDescripcion,
      ofertaTotal: ofertaTotal,
      solicitudId: solicitudId,
      solicitudTitulo: solicitudTitulo,
      solicitudImagenId: solicitudImagenId,
      unreadCount: unreadCount ?? this.unreadCount,
      ultimoMensaje: ultimoMensaje ?? this.ultimoMensaje,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class MensajeModel {
  final int id;
  final int conversacionId;
  final String remitenteTipo; // CLIENTE | PROVEEDOR
  final int remitenteId;
  final String? contenido;
  final String tipoContenido; // TEXT | IMAGE | CALL | EVENT
  final DateTime? enviadoAt;
  final DateTime? leidoAt;

  const MensajeModel({
    required this.id,
    required this.conversacionId,
    required this.remitenteTipo,
    required this.remitenteId,
    this.contenido,
    required this.tipoContenido,
    this.enviadoAt,
    this.leidoAt,
  });

  bool get esLeido => leidoAt != null;

  /// True si el mensaje es de tipo IMAGE. `ChatService` lo usa para
  /// reutilizar la imagen local recién enviada en vez de volver a
  /// descargarla cuando el servidor la confirma por WS.
  bool get tieneImagen => tipoContenido == 'IMAGE';

  /// Texto legible para previews/badges/notificaciones -- nunca el
  /// `contenido` crudo de un mensaje CALL/EVENT (JSON de uso interno, p.ej.
  /// `{"estado": "en_curso"}`), que de otro modo se filtraba tal cual a
  /// banners del sistema.
  String get previewText {
    switch (tipoContenido) {
      case 'IMAGE':
        return '📷 Imagen';
      case 'EVENT':
        return '📋 Actualización';
      case 'CALL':
        try {
          final data = jsonDecode(contenido ?? '{}') as Map<String, dynamic>;
          switch (data['estado'] as String? ?? 'en_curso') {
            case 'completada':
              return '📹 Videollamada';
            case 'sin_contestar':
              return '📵 Llamada perdida';
            case 'rechazada':
              return '❌ Videollamada rechazada';
            default:
              return '📹 Videollamada en curso';
          }
        } catch (_) {
          return '📹 Videollamada';
        }
      default:
        return contenido ?? '';
    }
  }

  factory MensajeModel.fromJson(Map<String, dynamic> j) {
    return MensajeModel(
      id: j['id'] as int,
      conversacionId: j['conversacion_id'] as int,
      remitenteTipo: j['remitente_tipo'] as String? ?? 'CLIENTE',
      remitenteId: j['remitente_id'] as int,
      contenido: j['contenido'] as String?,
      tipoContenido: j['tipo_contenido'] as String? ?? 'TEXT',
      enviadoAt: j['enviado_at'] != null
          ? DateTime.tryParse(j['enviado_at'] as String)
          : null,
      leidoAt: j['leido_at'] != null
          ? DateTime.tryParse(j['leido_at'] as String)
          : null,
    );
  }
}

class PaginatedConversacionesResponse {
  final List<ConversacionModel> items;
  final int total;
  final int page;
  final int limit;
  final int totalPages;
  final int unreadTotal;

  const PaginatedConversacionesResponse({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
    required this.totalPages,
    required this.unreadTotal,
  });

  factory PaginatedConversacionesResponse.fromJson(Map<String, dynamic> j) {
    return PaginatedConversacionesResponse(
      items: (j['items'] as List<dynamic>)
          .map((e) => ConversacionModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      total: j['total'] as int? ?? 0,
      page: j['page'] as int? ?? 1,
      limit: j['limit'] as int? ?? 20,
      totalPages: j['total_pages'] as int? ?? 0,
      unreadTotal: j['unread_total'] as int? ?? 0,
    );
  }
}

class PaginatedMensajesResponse {
  final List<MensajeModel> items;
  final int total;
  final int page;
  final int limit;
  final int totalPages;

  const PaginatedMensajesResponse({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
    required this.totalPages,
  });

  factory PaginatedMensajesResponse.fromJson(Map<String, dynamic> j) {
    return PaginatedMensajesResponse(
      items: (j['items'] as List<dynamic>)
          .map((e) => MensajeModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      total: j['total'] as int? ?? 0,
      page: j['page'] as int? ?? 1,
      limit: j['limit'] as int? ?? 50,
      totalPages: j['total_pages'] as int? ?? 0,
    );
  }
}
