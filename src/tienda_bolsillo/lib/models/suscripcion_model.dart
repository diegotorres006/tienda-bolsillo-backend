/// Estado de la suscripción del proveedor al plan de la plataforma.
/// Ver GET /pagos/mi-suscripcion.
class SuscripcionModel {
  final String planNombre;

  /// ACTIVA | VENCIDA | CANCELADA | PERIODO_GRACIA | PENDIENTE_PAGO
  final String estado;
  final DateTime? fechaVencimiento;
  final int? diasRestantes;
  final int? avisoUmbral; // 10, 5 o 2 si hoy corresponde avisar, si no null

  const SuscripcionModel({
    required this.planNombre,
    required this.estado,
    this.fechaVencimiento,
    this.diasRestantes,
    this.avisoUmbral,
  });

  /// El backend no expone un campo `tipo`/`es_freemium` explícito en esta
  /// respuesta — se infiere del nombre del plan, que el catálogo siembra
  /// como "Freemium" (ver database/migrations/052_fix_planes_suscripciones...).
  bool get esFreemium => planNombre.toLowerCase().contains('freemium');

  factory SuscripcionModel.fromJson(Map<String, dynamic> json) {
    return SuscripcionModel(
      planNombre: json['plan_nombre'] as String? ?? 'Plan',
      estado: json['estado'] as String? ?? 'ACTIVA',
      fechaVencimiento: json['fecha_vencimiento'] != null
          ? DateTime.tryParse(json['fecha_vencimiento'] as String)
          : null,
      diasRestantes: json['dias_restantes'] as int?,
      avisoUmbral: json['aviso_umbral'] as int?,
    );
  }
}
