/// Estado del ciclo de vida de un [Traspaso] entre locales de la misma red.
enum EstadoTraspaso {
  propuesto,
  aceptado,
  declinado,
  expirado,
  sinAtender,
  cancelado;

  static EstadoTraspaso fromString(String value) {
    switch (value) {
      case 'PROPUESTO':
        return EstadoTraspaso.propuesto;
      case 'ACEPTADO':
        return EstadoTraspaso.aceptado;
      case 'DECLINADO':
        return EstadoTraspaso.declinado;
      case 'EXPIRADO':
        return EstadoTraspaso.expirado;
      case 'SIN_ATENDER':
        return EstadoTraspaso.sinAtender;
      case 'CANCELADO':
        return EstadoTraspaso.cancelado;
      default:
        return EstadoTraspaso.propuesto;
    }
  }
}

/// Propuesta de traspasar una [Solicitud] de un local a otro dentro de la
/// misma red de proveedor (dueño + sucursales) -- por ejemplo cuando el
/// local de origen no puede atenderla y la cadena de escalamiento la ofrece
/// al siguiente local disponible.
class Traspaso {
  final int id;
  final int solicitudId;
  final String solicitudTitulo;
  final int? ofertaId;
  final int origenLocalId;
  final String origenLocalNombre;
  final int destinoLocalId;
  final String destinoLocalNombre;
  final EstadoTraspaso estado;

  /// True si el sistema lo propuso siguiendo la cadena de escalamiento;
  /// false si un miembro de la red lo propuso manualmente.
  final bool esAutomatico;
  final DateTime expiraEn;
  final DateTime? resueltoEn;
  final DateTime createdAt;

  Traspaso({
    required this.id,
    required this.solicitudId,
    required this.solicitudTitulo,
    this.ofertaId,
    required this.origenLocalId,
    required this.origenLocalNombre,
    required this.destinoLocalId,
    required this.destinoLocalNombre,
    required this.estado,
    required this.esAutomatico,
    required this.expiraEn,
    this.resueltoEn,
    required this.createdAt,
  });

  factory Traspaso.fromJson(Map<String, dynamic> json) {
    return Traspaso(
      id: json['id'] as int,
      solicitudId: json['solicitud_id'] as int,
      solicitudTitulo: json['solicitud_titulo'] as String,
      ofertaId: json['oferta_id'] as int?,
      origenLocalId: json['origen_local_id'] as int,
      origenLocalNombre: json['origen_local_nombre'] as String,
      destinoLocalId: json['destino_local_id'] as int,
      destinoLocalNombre: json['destino_local_nombre'] as String,
      estado: EstadoTraspaso.fromString(json['estado'] as String),
      esAutomatico: json['es_automatico'] as bool,
      expiraEn: DateTime.parse(json['expira_en'] as String),
      resueltoEn: json['resuelto_en'] == null
          ? null
          : DateTime.parse(json['resuelto_en'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Duration get tiempoRestante => expiraEn.difference(DateTime.now());
}

/// Un local dentro de la cadena de escalamiento de una red de proveedor:
/// el orden en que [Traspaso]s automáticos se ofrecen a cada local si el
/// anterior no atiende la solicitud.
class CadenaEscalamientoItem {
  final int localId;
  final String localNombre;
  final int orden;

  CadenaEscalamientoItem({
    required this.localId,
    required this.localNombre,
    required this.orden,
  });

  factory CadenaEscalamientoItem.fromJson(Map<String, dynamic> json) {
    return CadenaEscalamientoItem(
      localId: json['local_id'] as int,
      localNombre: json['local_nombre'] as String,
      orden: json['orden'] as int,
    );
  }
}
