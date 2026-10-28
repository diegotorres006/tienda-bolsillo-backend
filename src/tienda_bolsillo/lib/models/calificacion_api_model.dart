import 'package:tienda_bolsillo/models/enums.dart';

class CalificacionApiModel {
  final int id;
  final int usuarioId;
  final int? transaccionId;
  final int puntuacion;
  final String? comentario;
  final List<String>? tags;
  final AspectoCalificacionEnum aspectoEvaluado;
  final DateTime createdAt;

  CalificacionApiModel({
    required this.id,
    required this.usuarioId,
    this.transaccionId,
    required this.puntuacion,
    this.comentario,
    this.tags,
    required this.aspectoEvaluado,
    required this.createdAt,
  });

  factory CalificacionApiModel.fromJson(Map<String, dynamic> json) {
    return CalificacionApiModel(
      id: json['id'] as int,
      usuarioId: json['usuario_id'] as int,
      transaccionId: json['transaccion_id'] as int?,
      puntuacion: json['puntuacion'] as int,
      comentario: json['comentario'] as String?,
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e as String).toList(),
      aspectoEvaluado: AspectoCalificacionEnum.fromString(
        (json['aspecto_evaluado'] as String?) ?? 'EXPERIENCIA_GENERAL',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

class CalificacionUsuarioApiModel {
  final int id;
  final int evaluadorId;
  final int evaluadoId;
  final int? transaccionId;
  final int puntuacion;
  final String? comentario;
  final List<String>? tags;
  final DateTime createdAt;
  final DateTime updatedAt;

  CalificacionUsuarioApiModel({
    required this.id,
    required this.evaluadorId,
    required this.evaluadoId,
    this.transaccionId,
    required this.puntuacion,
    this.comentario,
    this.tags,
    required this.createdAt,
    required this.updatedAt,
  });

  factory CalificacionUsuarioApiModel.fromJson(Map<String, dynamic> json) {
    return CalificacionUsuarioApiModel(
      id: json['id'] as int,
      evaluadorId: json['evaluador_id'] as int,
      evaluadoId: json['evaluado_id'] as int,
      transaccionId: json['transaccion_id'] as int?,
      puntuacion: json['puntuacion'] as int,
      comentario: json['comentario'] as String?,
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e as String).toList(),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}

class CalificacionCreateRequest {
  final int? transaccionId;
  final int puntuacion;
  final String? comentario;
  final List<String>? tags;
  final AspectoCalificacionEnum aspectoEvaluado;

  CalificacionCreateRequest({
    this.transaccionId,
    required this.puntuacion,
    this.comentario,
    this.tags,
    required this.aspectoEvaluado,
  });

  Map<String, dynamic> toJson({bool includeTransaccionId = true}) {
    final comentarioTrimmed = comentario?.trim() ?? '';
    return {
      if (includeTransaccionId && transaccionId != null)
        'transaccion_id': transaccionId,
      'puntuacion': puntuacion,
      if (comentarioTrimmed.isNotEmpty) 'comentario': comentarioTrimmed,
      if (tags != null && tags!.isNotEmpty) 'tags': tags,
      'aspecto_evaluado': aspectoEvaluado.value,
    };
  }
}

class CalificacionUsuarioCreateRequest {
  final int puntuacion;
  final String? comentario;
  final List<String>? tags;

  CalificacionUsuarioCreateRequest({
    required this.puntuacion,
    this.comentario,
    this.tags,
  });

  Map<String, dynamic> toJson() {
    final comentarioTrimmed = comentario?.trim() ?? '';
    return {
      'puntuacion': puntuacion,
      if (comentarioTrimmed.isNotEmpty) 'comentario': comentarioTrimmed,
      if (tags != null && tags!.isNotEmpty) 'tags': tags,
    };
  }
}

class CalificacionTransaccionCreateRequest {
  final int transaccionId;
  // Opcional: la calificación de la app se pide de forma esporádica, no
  // atada a una transacción puntual.
  final CalificacionCreateRequest? app;
  final CalificacionUsuarioCreateRequest contraparte;

  CalificacionTransaccionCreateRequest({
    required this.transaccionId,
    this.app,
    required this.contraparte,
  });

  Map<String, dynamic> toJson() => {
    'transaccion_id': transaccionId,
    if (app != null) 'app': app!.toJson(includeTransaccionId: false),
    'contraparte': contraparte.toJson(),
  };
}

class CalificacionUpdateRequest {
  final int? puntuacion;
  final String? comentario;
  final AspectoCalificacionEnum? aspectoEvaluado;

  CalificacionUpdateRequest({
    this.puntuacion,
    this.comentario,
    this.aspectoEvaluado,
  });

  Map<String, dynamic> toJson() {
    return {
      if (puntuacion != null) 'puntuacion': puntuacion,
      if (comentario != null) 'comentario': comentario,
      if (aspectoEvaluado != null) 'aspecto_evaluado': aspectoEvaluado!.value,
    };
  }
}

class CalificacionTransaccionApiResponse {
  final int transaccionId;
  final String evaluadoNombre;
  final String evaluadoTipo;
  final CalificacionApiModel? app;
  final CalificacionUsuarioApiModel contraparte;
  final bool debeCalificarApp;

  /// False mientras la contraparte no califique: hasta entonces la
  /// calificación existe pero no es pública.
  final bool revelada;

  CalificacionTransaccionApiResponse({
    required this.transaccionId,
    required this.evaluadoNombre,
    required this.evaluadoTipo,
    this.app,
    required this.contraparte,
    this.debeCalificarApp = false,
    this.revelada = false,
  });

  factory CalificacionTransaccionApiResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    final appJson = json['app'] as Map<String, dynamic>?;
    return CalificacionTransaccionApiResponse(
      transaccionId: json['transaccion_id'] as int,
      evaluadoNombre: json['evaluado_nombre'] as String? ?? '',
      evaluadoTipo: json['evaluado_tipo'] as String? ?? '',
      app: appJson != null ? CalificacionApiModel.fromJson(appJson) : null,
      contraparte: CalificacionUsuarioApiModel.fromJson(
        json['contraparte'] as Map<String, dynamic>,
      ),
      debeCalificarApp: json['debe_calificar_app'] as bool? ?? false,
      revelada: json['revelada'] as bool? ?? false,
    );
  }
}

class CalificacionPaginatedResponse {
  final List<CalificacionApiModel> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  CalificacionPaginatedResponse({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  factory CalificacionPaginatedResponse.fromJson(Map<String, dynamic> json) {
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    return CalificacionPaginatedResponse(
      items: itemsJson
          .map((e) => CalificacionApiModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      page: json['page'] as int? ?? 1,
      limit: json['limit'] as int? ?? 10,
      total: json['total'] as int? ?? 0,
      totalPages: json['total_pages'] as int? ?? 0,
    );
  }
}

class CalificacionPromedioResponse {
  final double promedio;
  final int total;

  const CalificacionPromedioResponse({
    required this.promedio,
    required this.total,
  });

  factory CalificacionPromedioResponse.fromJson(Map<String, dynamic> json) {
    return CalificacionPromedioResponse(
      promedio: (json['promedio'] as num?)?.toDouble() ?? 0.0,
      total: json['total'] as int? ?? 0,
    );
  }
}
