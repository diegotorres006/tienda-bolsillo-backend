/// Cuánto cumple el negocio y qué se lo está bajando.
///
/// Ver GET /providers/me/cumplimiento. Es la métrica que decide el orden en
/// que sus ofertas aparecen frente a las de otros negocios.
class CumplimientoResponse {
  final int? porcentaje;
  final int totalEvaluados;
  final bool enGracia;
  final int pedidosParaSalirDeGracia;

  final int cumplidos;
  final int noConfirmados;
  final int entregasCanceladas;
  final int disputasPerdidas;

  const CumplimientoResponse({
    this.porcentaje,
    this.totalEvaluados = 0,
    this.enGracia = true,
    this.pedidosParaSalirDeGracia = 0,
    this.cumplidos = 0,
    this.noConfirmados = 0,
    this.entregasCanceladas = 0,
    this.disputasPerdidas = 0,
  });

  bool get tieneFallos =>
      noConfirmados > 0 || entregasCanceladas > 0 || disputasPerdidas > 0;

  factory CumplimientoResponse.fromJson(Map<String, dynamic> json) {
    return CumplimientoResponse(
      porcentaje: (json['porcentaje'] as num?)?.toInt(),
      totalEvaluados: json['total_evaluados'] as int? ?? 0,
      enGracia: json['en_gracia'] as bool? ?? true,
      pedidosParaSalirDeGracia:
          json['pedidos_para_salir_de_gracia'] as int? ?? 0,
      cumplidos: json['cumplidos'] as int? ?? 0,
      noConfirmados: json['no_confirmados'] as int? ?? 0,
      entregasCanceladas: json['entregas_canceladas'] as int? ?? 0,
      disputasPerdidas: json['disputas_perdidas'] as int? ?? 0,
    );
  }
}
