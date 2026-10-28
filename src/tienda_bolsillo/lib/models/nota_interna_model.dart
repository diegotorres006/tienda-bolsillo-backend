class NotaInterna {
  final int id;
  final int solicitudId;
  final int usuarioId;
  final int? localId;
  final String autorNombre;
  final String mensaje;
  final DateTime createdAt;

  NotaInterna({
    required this.id,
    required this.solicitudId,
    required this.usuarioId,
    this.localId,
    required this.autorNombre,
    required this.mensaje,
    required this.createdAt,
  });

  factory NotaInterna.fromJson(Map<String, dynamic> json) {
    return NotaInterna(
      id: json['id'] as int,
      solicitudId: json['solicitud_id'] as int,
      usuarioId: json['usuario_id'] as int,
      localId: json['local_id'] as int?,
      autorNombre: json['autor_nombre'] as String,
      mensaje: json['mensaje'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
