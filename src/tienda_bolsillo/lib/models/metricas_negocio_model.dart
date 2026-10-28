class MetricasNegocio {
  final int proveedorId;
  final String? nombreComercial;

  final int totalOfertasCreadas;
  final double? tiempoRespuestaPromedioSegundos;

  final int ventasCompletadas;

  /// 0.0–1.0. Null si no hubo ofertas en el rango: una tasa sobre cero
  /// ofertas no es 0%, es "no hay nada que medir".
  final double? tasaConversionOfertas;
  final double? tiempoCicloPromedioSegundos;

  final int pedidosRetiroLocal;
  final int pedidosDomicilio;

  final double ingresosTotales;
  final double? ticketPromedio;

  final int entregasDomicilioEvaluadas;
  final double? tasaCumplimientoTiemposEnvio;

  const MetricasNegocio({
    required this.proveedorId,
    this.nombreComercial,
    this.totalOfertasCreadas = 0,
    this.tiempoRespuestaPromedioSegundos,
    this.ventasCompletadas = 0,
    this.tasaConversionOfertas,
    this.tiempoCicloPromedioSegundos,
    this.pedidosRetiroLocal = 0,
    this.pedidosDomicilio = 0,
    this.ingresosTotales = 0,
    this.ticketPromedio,
    this.entregasDomicilioEvaluadas = 0,
    this.tasaCumplimientoTiemposEnvio,
  });

  /// Distingue "todavía no vendiste" de "no pudimos cargar los datos"
  bool get sinActividad => totalOfertasCreadas == 0 && ventasCompletadas == 0;

  factory MetricasNegocio.fromJson(Map<String, dynamic> json) {
    double? decimal(String clave) => (json[clave] as num?)?.toDouble();

    return MetricasNegocio(
      proveedorId: json['proveedor_id'] as int,
      nombreComercial: json['nombre_comercial'] as String?,
      totalOfertasCreadas: json['total_ofertas_creadas'] as int? ?? 0,
      tiempoRespuestaPromedioSegundos: decimal(
        'tiempo_respuesta_promedio_segundos',
      ),
      ventasCompletadas: json['ventas_completadas'] as int? ?? 0,
      tasaConversionOfertas: decimal('tasa_conversion_ofertas'),
      tiempoCicloPromedioSegundos: decimal('tiempo_ciclo_promedio_segundos'),
      pedidosRetiroLocal: json['pedidos_retiro_local'] as int? ?? 0,
      pedidosDomicilio: json['pedidos_domicilio'] as int? ?? 0,
      ingresosTotales: decimal('ingresos_totales') ?? 0,
      ticketPromedio: decimal('ticket_promedio'),
      entregasDomicilioEvaluadas:
          json['entregas_domicilio_evaluadas'] as int? ?? 0,
      tasaCumplimientoTiemposEnvio: decimal('tasa_cumplimiento_tiempos_envio'),
    );
  }
}

enum RangoMetricas {
  semana('7 días', 7),
  mes('30 días', 30),
  trimestre('90 días', 90);

  final String label;
  final int dias;
  const RangoMetricas(this.label, this.dias);
}

class MetricaSeriePunto {
  final DateTime fecha;
  final int ventasCompletadas;
  final double ingresosTotales;

  const MetricaSeriePunto({
    required this.fecha,
    required this.ventasCompletadas,
    required this.ingresosTotales,
  });

  factory MetricaSeriePunto.fromJson(Map<String, dynamic> json) {
    return MetricaSeriePunto(
      fecha: DateTime.parse(json['fecha'] as String),
      ventasCompletadas: json['ventas_completadas'] as int? ?? 0,
      ingresosTotales: (json['ingresos_totales'] as num?)?.toDouble() ?? 0,
    );
  }
}

class MetricasSerie {
  final String granularidad;
  final List<MetricaSeriePunto> puntos;

  const MetricasSerie({required this.granularidad, required this.puntos});

  bool get esSemanal => granularidad == 'semana';

  factory MetricasSerie.fromJson(Map<String, dynamic> json) {
    return MetricasSerie(
      granularidad: json['granularidad'] as String? ?? 'dia',
      puntos: (json['puntos'] as List<dynamic>? ?? [])
          .map((p) => MetricaSeriePunto.fromJson(p as Map<String, dynamic>))
          .toList(),
    );
  }
}

class MetricaCategoria {
  final String categoria;
  final int ventasCompletadas;
  final double ingresosTotales;

  const MetricaCategoria({
    required this.categoria,
    required this.ventasCompletadas,
    required this.ingresosTotales,
  });

  factory MetricaCategoria.fromJson(Map<String, dynamic> json) {
    return MetricaCategoria(
      categoria: json['categoria'] as String? ?? 'Sin categoría',
      ventasCompletadas: json['ventas_completadas'] as int? ?? 0,
      ingresosTotales: (json['ingresos_totales'] as num?)?.toDouble() ?? 0,
    );
  }
}

class MetricaDiaSemana {
  final int diaSemana;
  final int ventasCompletadas;
  final double ingresosTotales;

  const MetricaDiaSemana({
    required this.diaSemana,
    required this.ventasCompletadas,
    required this.ingresosTotales,
  });

  static const _nombres = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

  String get abreviatura => _nombres[(diaSemana - 1).clamp(0, 6)];

  factory MetricaDiaSemana.fromJson(Map<String, dynamic> json) {
    return MetricaDiaSemana(
      diaSemana: json['dia_semana'] as int? ?? 1,
      ventasCompletadas: json['ventas_completadas'] as int? ?? 0,
      ingresosTotales: (json['ingresos_totales'] as num?)?.toDouble() ?? 0,
    );
  }
}
