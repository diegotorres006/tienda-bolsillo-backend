import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/metricas_negocio_model.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/widgets/provider/metricas_card.dart'
    show MetricasFormato;
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';

const _paletaGraficos = [
  AppTheme.primaryColor,
  AppTheme.secondaryColor,
  AppTheme.infoColor,
  AppTheme.warningColor,
  AppTheme.successColor,
  AppTheme.errorColor,
];

class MetricasProveedorScreen extends StatefulWidget {
  const MetricasProveedorScreen({super.key});

  @override
  State<MetricasProveedorScreen> createState() =>
      _MetricasProveedorScreenState();
}

class _MetricasProveedorScreenState extends State<MetricasProveedorScreen> {
  final _service = ProveedorService();

  RangoMetricas _rango = RangoMetricas.mes;

  DateTimeRange? _rangoCustom;

  MetricasNegocio? _metricas;
  MetricasSerie? _serie;
  List<MetricaCategoria> _categorias = [];
  List<MetricaDiaSemana> _diaSemana = [];
  bool _cargando = true;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  (DateTime, DateTime) get _rangoActivo {
    final custom = _rangoCustom;
    if (custom != null) return (custom.start, custom.end);
    final hasta = DateTime.now();
    return (hasta.subtract(Duration(days: _rango.dias)), hasta);
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _fallo = false;
    });

    final (desde, hasta) = _rangoActivo;
    final resultados = await Future.wait([
      _service.getMisMetricas(desde: desde, hasta: hasta),
      _service.getMiSerieMetricas(desde: desde, hasta: hasta),
      _service.getMisMetricasPorCategoria(desde: desde, hasta: hasta),
      _service.getMisMetricasPorDiaSemana(desde: desde, hasta: hasta),
    ]);

    if (!mounted) return;
    final datos = resultados[0] as MetricasNegocio?;
    setState(() {
      _metricas = datos;
      _serie = resultados[1] as MetricasSerie?;
      _categorias = resultados[2] as List<MetricaCategoria>;
      _diaSemana = resultados[3] as List<MetricaDiaSemana>;
      _fallo = datos == null;
      _cargando = false;
    });
  }

  void _cambiarRango(RangoMetricas rango) {
    if (rango == _rango && _rangoCustom == null) return;
    setState(() {
      _rango = rango;
      _rangoCustom = null;
    });
    _cargar();
  }

  Future<void> _elegirRangoCustom() async {
    final ahora = DateTime.now();
    final elegido = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 2),
      lastDate: ahora,
      initialDateRange: _rangoCustom,
      helpText: 'Elige el rango de fechas',
    );
    if (elegido == null) return;
    setState(() => _rangoCustom = elegido);
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: const SimpleAppBar(title: 'Mis métricas'),
      body: SafeArea(
        child: Column(
          children: [
            _selectorRango(),
            Expanded(child: _cuerpo()),
          ],
        ),
      ),
    );
  }

  Widget _selectorRango() {
    final custom = _rangoCustom;
    final formato = DateFormat('d MMM', 'es');

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing12),
        vertical: AppTheme.scale(context, AppTheme.spacing6),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final rango in RangoMetricas.values)
                    Padding(
                      padding: EdgeInsets.only(
                        right: AppTheme.scale(context, AppTheme.spacing6),
                      ),
                      child: _ChipRango(
                        label: rango.label,
                        seleccionado: custom == null && rango == _rango,
                        onTap: () => _cambiarRango(rango),
                      ),
                    ),
                  _ChipRango(
                    label: custom == null
                        ? 'Elegir fechas'
                        : '${formato.format(custom.start)} - '
                              '${formato.format(custom.end)}',
                    seleccionado: custom != null,
                    icono: LucideIcons.calendar,
                    onTap: _elegirRangoCustom,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cuerpo() {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }

    final m = _metricas;
    if (_fallo || m == null) {
      return _Vacio(
        icono: LucideIcons.cloudOff,
        titulo: 'No pudimos cargar tus métricas',
        detalle: 'Revisa tu conexión e inténtalo de nuevo.',
        onReintentar: _cargar,
      );
    }
    if (m.sinActividad) {
      return _Vacio(
        icono: LucideIcons.chartNoAxesColumn,
        titulo: 'Todavía no hay nada que medir',
        detalle:
            'No creaste ofertas en este período. Cuando respondas solicitudes, '
            'aquí verás cuánto vendes y qué tan rápido respondes.',
        onReintentar: _cargar,
      );
    }

    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing12),
          0,
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing18),
        ),
        children: [
          if (_serie != null && _serie!.puntos.isNotEmpty)
            _GraficoSerie(serie: _serie!),
          if (_diaSemana.any((d) => d.ventasCompletadas > 0))
            _GraficoDiaSemana(dias: _diaSemana),
          _Grupo(
            titulo: 'Cuánto vendiste',
            filas: [
              _Fila('Ingresos', MetricasFormato.dinero(m.ingresosTotales)),
              _Fila('Ventas completadas', '${m.ventasCompletadas}'),
              _Fila(
                'Ticket promedio',
                MetricasFormato.dineroOpcional(m.ticketPromedio),
              ),
            ],
          ),
          if (_categorias.isNotEmpty)
            _GraficoCategorias(categorias: _categorias),
          _Grupo(
            titulo: 'Cómo respondes',
            filas: [
              _Fila('Ofertas creadas', '${m.totalOfertasCreadas}'),
              _Fila(
                'Tiempo de respuesta',
                MetricasFormato.duracion(m.tiempoRespuestaPromedioSegundos),
                detalle: 'Desde que se publica la solicitud hasta que ofertas',
              ),
              _Fila(
                'Conversión',
                MetricasFormato.porcentaje(m.tasaConversionOfertas),
                detalle: 'De cada oferta que haces, cuántas terminan en venta',
              ),
              _Fila(
                'Tiempo de ciclo',
                MetricasFormato.duracion(m.tiempoCicloPromedioSegundos),
                detalle: 'Desde la solicitud del cliente hasta la entrega',
              ),
            ],
          ),
          if (m.totalOfertasCreadas > 0)
            _GraficoConversion(
              ofertas: m.totalOfertasCreadas,
              ventas: m.ventasCompletadas,
            ),
          _Grupo(
            titulo: 'Cómo entregas',
            filas: [
              _Fila('Retiro en local', '${m.pedidosRetiroLocal}'),
              _Fila('A domicilio', '${m.pedidosDomicilio}'),
              _Fila(
                'Cumples el tiempo prometido',
                MetricasFormato.porcentaje(m.tasaCumplimientoTiemposEnvio),
                detalle: m.entregasDomicilioEvaluadas == 0
                    ? 'Aún no hay entregas a domicilio con tiempo prometido'
                    : 'Sobre ${m.entregasDomicilioEvaluadas} '
                          'entrega${m.entregasDomicilioEvaluadas == 1 ? '' : 's'} '
                          'a domicilio',
              ),
            ],
          ),
          if (m.pedidosRetiroLocal + m.pedidosDomicilio > 0)
            _GraficoEntrega(
              retiroLocal: m.pedidosRetiroLocal,
              domicilio: m.pedidosDomicilio,
            ),
          if (m.entregasDomicilioEvaluadas > 0)
            _GraficoCumplimiento(
              evaluadas: m.entregasDomicilioEvaluadas,
              tasaCumplimiento: m.tasaCumplimientoTiemposEnvio ?? 0,
            ),
        ],
      ),
    );
  }
}

class _ChipRango extends StatelessWidget {
  final String label;
  final bool seleccionado;
  final VoidCallback onTap;
  final IconData? icono;

  const _ChipRango({
    required this.label,
    required this.seleccionado,
    required this.onTap,
    this.icono,
  });

  @override
  Widget build(BuildContext context) {
    final color = seleccionado ? AppTheme.white : AppTheme.textSecondary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing12),
          vertical: AppTheme.scale(context, AppTheme.spacing6),
        ),
        decoration: BoxDecoration(
          color: seleccionado ? AppTheme.primaryColor : AppTheme.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: Border.all(color: AppTheme.border, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icono != null) ...[
              Icon(
                icono,
                size: AppTheme.scale(context, AppTheme.icon14),
                color: color,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
            ],
            Text(
              label,
              style: AppTheme.caption.copyWith(
                color: color,
                fontWeight: seleccionado ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Grupo extends StatelessWidget {
  final String titulo;
  final List<_Fila> filas;

  const _Grupo({required this.titulo, required this.filas});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        top: AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: AppTheme.label.copyWith(fontWeight: FontWeight.w700),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radius10),
              border: Border.all(color: AppTheme.border, width: 1),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing12),
              vertical: AppTheme.scale(context, AppTheme.spacing4),
            ),
            child: Column(children: filas),
          ),
        ],
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  final String etiqueta;
  final String valor;
  final String? detalle;

  const _Fila(this.etiqueta, this.valor, {this.detalle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etiqueta, style: AppTheme.bodyMedium),
                if (detalle != null) Text(detalle!, style: AppTheme.bodySmall),
              ],
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
          Text(
            valor,
            style: AppTheme.bodyLarge.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _Vacio extends StatelessWidget {
  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback onReintentar;

  const _Vacio({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.onReintentar,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icono,
              size: AppTheme.scale(context, AppTheme.icon36),
              color: AppTheme.textTertiary,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: AppTheme.bodyLarge,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            Text(
              detalle,
              textAlign: TextAlign.center,
              style: AppTheme.bodySmall,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            TextButton(
              onPressed: onReintentar,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Marco compartido por los 4 gráficos: título + caja con el mismo estilo
/// que los `_Grupo` de texto, para un solo diseño coherente.
class _CajaGrafico extends StatelessWidget {
  final String titulo;
  final String? subtitulo;
  final Widget child;

  const _CajaGrafico({
    required this.titulo,
    this.subtitulo,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        top: AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: AppTheme.label.copyWith(fontWeight: FontWeight.w700),
          ),
          if (subtitulo != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
            Text(subtitulo!, style: AppTheme.bodySmall),
          ],
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing12),
            ),
            decoration: BoxDecoration(
              color: AppTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radius10),
              border: Border.all(color: AppTheme.border, width: 1),
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Leyenda compartida por los gráficos de pastel/dona: punto de color +
/// etiqueta + valor, en una fila.
class _Leyenda extends StatelessWidget {
  final Color color;
  final String texto;

  const _Leyenda({required this.color, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing3),
      ),
      child: Row(
        children: [
          Container(
            width: AppTheme.scale(context, 10),
            height: AppTheme.scale(context, 10),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Expanded(
            child: Text(
              texto,
              style: AppTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Serie de tiempo de ingresos -- línea con el área rellena, un punto por
/// día o por semana según lo que haya decidido el backend.
class _GraficoSerie extends StatelessWidget {
  final MetricasSerie serie;

  const _GraficoSerie({required this.serie});

  @override
  Widget build(BuildContext context) {
    final puntos = serie.puntos;
    // "29 jul" en vez de "29/7": con solo números, día y mes se confunden
    // (¿cuál es cuál?) -- el nombre del mes lo saca de dudas.
    final formato = DateFormat('d MMM', 'es');
    final maxIngreso = puntos.fold<double>(
      0,
      (max, p) => p.ingresosTotales > max ? p.ingresosTotales : max,
    );
    final intervaloEtiquetas = (puntos.length / 5).ceil().clamp(
      1,
      puntos.length,
    );

    final maxY = maxIngreso <= 0 ? 1.0 : maxIngreso * 1.2;

    // "Sem 29/7" en vez de solo "29/7" cuando es semanal -- una fecha sola
    // no deja claro que es el inicio de una semana, no un día puntual.
    String etiquetaFecha(DateTime fecha) => serie.esSemanal
        ? 'Sem ${formato.format(fecha)}'
        : formato.format(fecha);

    return _CajaGrafico(
      titulo: 'Evolución de ingresos',
      subtitulo: serie.esSemanal ? 'Por semana' : 'Por día',
      child: SizedBox(
        height: AppTheme.scale(context, 200),
        child: puntos.length < 2
            ? Center(
                child: Text(
                  'No hay suficientes datos para graficar una tendencia',
                  textAlign: TextAlign.center,
                  style: AppTheme.bodySmall,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: LineChart(
                      LineChartData(
                        minY: 0,
                        maxY: maxY,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: maxY / 3,
                          getDrawingHorizontalLine: (value) =>
                              FlLine(color: AppTheme.border, strokeWidth: 1),
                        ),
                        borderData: FlBorderData(show: false),
                        lineTouchData: LineTouchData(
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipItems: (spots) => spots.map((s) {
                              final i = s.x.toInt();
                              if (i < 0 || i >= puntos.length) return null;
                              return LineTooltipItem(
                                '${etiquetaFecha(puntos[i].fecha)}\n'
                                '${MetricasFormato.dinero(puntos[i].ingresosTotales)}',
                                AppTheme.caption.copyWith(
                                  color: AppTheme.white,
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: AppTheme.scale(context, 42),
                              interval: maxY / 3,
                              getTitlesWidget: (value, meta) => Text(
                                _montoCompacto(value),
                                style: AppTheme.caption,
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: AppTheme.scale(context, 24),
                              interval: intervaloEtiquetas.toDouble(),
                              // Sin esto, fl_chart fuerza una etiqueta extra
                              // en el primer/último punto -- fechas pegadas.
                              minIncluded: false,
                              maxIncluded: false,
                              getTitlesWidget: (value, meta) {
                                final i = value.toInt();
                                if (i < 0 || i >= puntos.length) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: EdgeInsets.only(
                                    top: AppTheme.scale(
                                      context,
                                      AppTheme.spacing4,
                                    ),
                                  ),
                                  child: Text(
                                    etiquetaFecha(puntos[i].fecha),
                                    style: AppTheme.caption,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < puntos.length; i++)
                                FlSpot(i.toDouble(), puntos[i].ingresosTotales),
                            ],
                            isCurved: false,
                            color: AppTheme.primaryColor,
                            barWidth: 2.5,
                            dotData: FlDotData(
                              show: true,
                              getDotPainter: (spot, percent, bar, index) =>
                                  FlDotCirclePainter(
                                    radius: AppTheme.scale(context, 3),
                                    color: AppTheme.primaryColor,
                                    strokeWidth: 0,
                                  ),
                            ),
                            belowBarData: BarAreaData(
                              show: true,
                              color: AppTheme.primaryColor.withValues(
                                alpha: 0.12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
                  Text(
                    'Toca un punto para ver el detalle',
                    style: AppTheme.caption,
                  ),
                ],
              ),
      ),
    );
  }

  /// "$1.2k" en vez de "$1234.00" -- en el eje Y no hay espacio para
  /// decimales ni separador de miles largo.
  String _montoCompacto(double valor) {
    if (valor >= 1000) return '\$${(valor / 1000).toStringAsFixed(1)}k';
    return '\$${valor.round()}';
  }
}

/// Barras de "ofertas creadas" vs "ventas completadas" -- versión visual
/// del mismo dato que ya muestra la fila de texto "Conversión".
class _GraficoConversion extends StatelessWidget {
  final int ofertas;
  final int ventas;

  const _GraficoConversion({required this.ofertas, required this.ventas});

  @override
  Widget build(BuildContext context) {
    final maxY = (ofertas > ventas ? ofertas : ventas).toDouble();

    return _CajaGrafico(
      titulo: 'Ofertas vs. ventas',
      child: SizedBox(
        height: AppTheme.scale(context, 150),
        child: BarChart(
          BarChartData(
            maxY: maxY <= 0 ? 1 : maxY * 1.2,
            alignment: BarChartAlignment.spaceEvenly,
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (value, meta) => Padding(
                    padding: EdgeInsets.only(
                      top: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    child: Text(
                      value == 0 ? 'Ofertas' : 'Ventas',
                      style: AppTheme.caption,
                    ),
                  ),
                ),
              ),
            ),
            barGroups: [
              BarChartGroupData(
                x: 0,
                barRods: [
                  BarChartRodData(
                    toY: ofertas.toDouble(),
                    color: AppTheme.infoColor,
                    width: AppTheme.scale(context, 32),
                    borderRadius: BorderRadius.circular(AppTheme.radius6),
                  ),
                ],
              ),
              BarChartGroupData(
                x: 1,
                barRods: [
                  BarChartRodData(
                    toY: ventas.toDouble(),
                    color: AppTheme.successColor,
                    width: AppTheme.scale(context, 32),
                    borderRadius: BorderRadius.circular(AppTheme.radius6),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barras de ingresos por día de la semana -- suma todas las semanas del
/// rango, para detectar patrones como "vendo más los sábados".
class _GraficoDiaSemana extends StatelessWidget {
  final List<MetricaDiaSemana> dias;

  const _GraficoDiaSemana({required this.dias});

  @override
  Widget build(BuildContext context) {
    final maxIngreso = dias.fold<double>(
      0,
      (max, d) => d.ingresosTotales > max ? d.ingresosTotales : max,
    );

    return _CajaGrafico(
      titulo: 'Patrón semanal de ventas',
      subtitulo: 'Cantidad de ventas por día, sumando todo el rango elegido',
      child: SizedBox(
        height: AppTheme.scale(context, 170),
        child: BarChart(
          BarChartData(
            maxY: maxIngreso <= 0 ? 1 : maxIngreso * 1.35,
            alignment: BarChartAlignment.spaceAround,
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            // El número de ventas se muestra como tooltip siempre visible
            // -- acá interesa verlo de un vistazo, no descubrirlo tocando.
            barTouchData: BarTouchData(
              enabled: false,
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (group) => Colors.transparent,
                tooltipPadding: EdgeInsets.zero,
                tooltipMargin: AppTheme.scale(context, AppTheme.spacing4),
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final ventas = dias[groupIndex].ventasCompletadas;
                  return BarTooltipItem(
                    ventas == 0 ? '' : '$ventas',
                    AppTheme.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  );
                },
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (value, meta) {
                    final i = value.toInt();
                    if (i < 0 || i >= dias.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: EdgeInsets.only(
                        top: AppTheme.scale(context, AppTheme.spacing6),
                      ),
                      child: Text(dias[i].abreviatura, style: AppTheme.caption),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < dias.length; i++)
                BarChartGroupData(
                  x: i,
                  showingTooltipIndicators: [0],
                  barRods: [
                    BarChartRodData(
                      toY: dias[i].ingresosTotales,
                      color: AppTheme.primaryColor,
                      width: AppTheme.scale(context, 18),
                      borderRadius: BorderRadius.circular(AppTheme.radius4),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GraficoEntrega extends StatelessWidget {
  final int retiroLocal;
  final int domicilio;

  const _GraficoEntrega({required this.retiroLocal, required this.domicilio});

  @override
  Widget build(BuildContext context) {
    final total = retiroLocal + domicilio;
    Color colorRetiro = AppTheme.primaryColor;
    Color colorDomicilio = AppTheme.secondaryColor;

    return _CajaGrafico(
      titulo: 'Método de entrega',
      child: Row(
        children: [
          SizedBox(
            height: AppTheme.scale(context, 120),
            width: AppTheme.scale(context, 120),
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: AppTheme.scale(context, 32),
                sections: [
                  if (retiroLocal > 0)
                    PieChartSectionData(
                      value: retiroLocal.toDouble(),
                      color: colorRetiro,
                      showTitle: false,
                      radius: AppTheme.scale(context, 28),
                    ),
                  if (domicilio > 0)
                    PieChartSectionData(
                      value: domicilio.toDouble(),
                      color: colorDomicilio,
                      showTitle: false,
                      radius: AppTheme.scale(context, 28),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Leyenda(
                  color: colorRetiro,
                  texto:
                      'Retiro en local · $retiroLocal'
                      ' (${total > 0 ? (retiroLocal / total * 100).round() : 0}%)',
                ),
                _Leyenda(
                  color: colorDomicilio,
                  texto:
                      'A domicilio · $domicilio'
                      ' (${total > 0 ? (domicilio / total * 100).round() : 0}%)',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dona de cumplimiento del tiempo de envío prometido -- misma info que
/// "Cumples el tiempo prometido", pero como proporción de un vistazo.
class _GraficoCumplimiento extends StatelessWidget {
  final int evaluadas;
  final double tasaCumplimiento;

  const _GraficoCumplimiento({
    required this.evaluadas,
    required this.tasaCumplimiento,
  });

  @override
  Widget build(BuildContext context) {
    final cumplidas = (evaluadas * tasaCumplimiento).round();
    final tarde = evaluadas - cumplidas;
    const colorCumplidas = AppTheme.successColor;
    const colorTarde = AppTheme.errorColor;

    return _CajaGrafico(
      titulo: 'Cumplimiento de envío',
      subtitulo: 'Entregas a domicilio con tiempo prometido',
      child: Row(
        children: [
          SizedBox(
            height: AppTheme.scale(context, 120),
            width: AppTheme.scale(context, 120),
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: AppTheme.scale(context, 32),
                sections: [
                  if (cumplidas > 0)
                    PieChartSectionData(
                      value: cumplidas.toDouble(),
                      color: colorCumplidas,
                      showTitle: false,
                      radius: AppTheme.scale(context, 28),
                    ),
                  if (tarde > 0)
                    PieChartSectionData(
                      value: tarde.toDouble(),
                      color: colorTarde,
                      showTitle: false,
                      radius: AppTheme.scale(context, 28),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Leyenda(
                  color: colorCumplidas,
                  texto:
                      'A tiempo · $cumplidas'
                      ' (${MetricasFormato.porcentaje(tasaCumplimiento)})',
                ),
                _Leyenda(
                  color: colorTarde,
                  texto:
                      'Tarde · $tarde'
                      ' (${MetricasFormato.porcentaje(evaluadas > 0 ? tarde / evaluadas : 0)})',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GraficoCategorias extends StatelessWidget {
  final List<MetricaCategoria> categorias;

  const _GraficoCategorias({required this.categorias});

  @override
  Widget build(BuildContext context) {
    final total = categorias.fold<double>(0, (t, c) => t + c.ingresosTotales);

    return _CajaGrafico(
      titulo: 'Ventas por categoría',
      child: Column(
        children: [
          SizedBox(
            height: AppTheme.scale(context, 140),
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: AppTheme.scale(context, 30),
                sections: [
                  for (var i = 0; i < categorias.length; i++)
                    PieChartSectionData(
                      value: categorias[i].ingresosTotales,
                      color: _paletaGraficos[i % _paletaGraficos.length],
                      showTitle: false,
                      radius: AppTheme.scale(context, 32),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
          for (var i = 0; i < categorias.length; i++)
            _Leyenda(
              color: _paletaGraficos[i % _paletaGraficos.length],
              texto:
                  '${categorias[i].categoria} · '
                  '${MetricasFormato.dinero(categorias[i].ingresosTotales)}'
                  ' (${total > 0 ? (categorias[i].ingresosTotales / total * 100).round() : 0}%)',
            ),
        ],
      ),
    );
  }
}
