import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/metricas_negocio_model.dart';

/// Resumen de los últimos 30 días en la pantalla de inicio del proveedor.
///
/// Reemplaza al gráfico de barras de ejemplo. Muestra solo cuatro números
/// porque comparte el alto con el banner: el resto vive en la pantalla de
/// detalle, a un toque.
///
/// Ocultar/mostrar esta sección (para que el banner ocupe toda la pantalla)
/// es responsabilidad de quien la embebe -- ver
/// `ProviderHomeScreen._metricasExpandida` -- no de esta tarjeta.
class MetricasCard extends StatelessWidget {
  final MetricasNegocio? metricas;
  final bool cargando;
  final bool compact;
  final VoidCallback? onTap;
  // Si se provee, se muestra una flecha hacia abajo al fondo de la tarjeta
  // para que quien la embebe pueda ocultar toda la sección (ver
  // ProviderHomeScreen._buildMetricasColapsada).
  final VoidCallback? onCollapse;

  const MetricasCard({
    super.key,
    required this.metricas,
    this.cargando = false,
    this.compact = false,
    this.onTap,
    this.onCollapse,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dense = compact || constraints.maxWidth < 220;

        final cardPadding = AppTheme.scale(
          context,
          dense ? AppTheme.spacing9 : AppTheme.spacing12,
        );

        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              color: AppTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radius10),
              border: Border.all(color: AppTheme.border, width: 1),
              boxShadow: AppTheme.shadowSmall,
            ),
            // La franja de colapsar necesita llegar hasta el borde inferior
            // real de la tarjeta (sin el padding que tiene el resto del
            // contenido) -- clipBehavior hace que sus esquinas cuadradas se
            // recorten con el mismo radio redondeado de la tarjeta.
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      cardPadding,
                      cardPadding,
                      cardPadding,
                      onCollapse != null ? 0 : cardPadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.chartColumn,
                              size: AppTheme.scale(context, AppTheme.icon16),
                              color: AppTheme.primaryColor,
                            ),
                            SizedBox(
                              width: AppTheme.scale(context, AppTheme.spacing6),
                            ),
                            Expanded(
                              child: Text(
                                'Mis métricas',
                                style: AppTheme.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: AppTheme.scale(
                                  context,
                                  AppTheme.spacing6,
                                ),
                                vertical: AppTheme.scale(
                                  context,
                                  AppTheme.spacing2,
                                ),
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.white,
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusFull,
                                ),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Text(
                                '30 días',
                                style: AppTheme.caption.copyWith(
                                  color: AppTheme.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (onTap != null) ...[
                              SizedBox(
                                width: AppTheme.scale(
                                  context,
                                  AppTheme.spacing2,
                                ),
                              ),
                              Icon(
                                LucideIcons.chevronRight,
                                size: AppTheme.scale(context, AppTheme.icon16),
                                color: AppTheme.textTertiary,
                              ),
                            ],
                          ],
                        ),
                        SizedBox(
                          height: AppTheme.scale(
                            context,
                            dense ? AppTheme.spacing6 : AppTheme.spacing9,
                          ),
                        ),
                        Expanded(child: _cuerpo(context, dense)),
                      ],
                    ),
                  ),
                ),
                if (onCollapse != null)
                  SizedBox(
                    width: double.infinity,
                    // Antes solo la flecha era tappable (18dp de área
                    // real): ahora toda la franja lo es, pegada al borde
                    // inferior de la tarjeta, y se oscurece un poco para que
                    // se note que es una zona interactiva aparte, no solo un
                    // ícono decorativo.
                    child: Material(
                      color: AppTheme.black.withValues(alpha: 0.05),
                      child: InkWell(
                        onTap: onCollapse,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: AppTheme.scale(
                              context,
                              AppTheme.spacing4,
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              LucideIcons.chevronDown,
                              size: AppTheme.scale(context, AppTheme.icon18),
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _cuerpo(BuildContext context, bool dense) {
    if (cargando) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }

    final m = metricas;
    if (m == null) {
      return _Mensaje(
        icono: LucideIcons.cloudOff,
        texto: 'No pudimos cargar tus métricas.',
      );
    }
    if (m.sinActividad) {
      return _Mensaje(
        icono: LucideIcons.chartNoAxesColumn,
        texto: 'Cuando empieces a ofertar, aquí verás cómo te va.',
      );
    }

    final espacio = AppTheme.scale(context, AppTheme.spacing6);

    return Column(
      children: [
        Expanded(
          child: _KpiRow(
            valor: MetricasFormato.dinero(m.ingresosTotales),
            etiqueta: 'Ingresos',
            icono: LucideIcons.dollarSign,
            color: AppTheme.successColor,
            dense: dense,
          ),
        ),
        SizedBox(height: espacio),
        Expanded(
          child: _KpiRow(
            valor: '${m.ventasCompletadas}',
            etiqueta: 'Ventas',
            icono: LucideIcons.shoppingBag,
            color: AppTheme.infoColor,
            dense: dense,
          ),
        ),
        SizedBox(height: espacio),
        Expanded(
          child: _KpiRow(
            valor: MetricasFormato.dineroOpcional(m.ticketPromedio),
            etiqueta: 'Ticket promedio',
            icono: LucideIcons.receipt,
            color: AppTheme.warningColor,
            dense: dense,
          ),
        ),
        SizedBox(height: espacio),
        Expanded(
          child: _KpiRow(
            valor: MetricasFormato.porcentaje(m.tasaConversionOfertas),
            etiqueta: 'Conversión',
            icono: LucideIcons.trendingUp,
            color: AppTheme.primaryColor,
            dense: dense,
          ),
        ),
      ],
    );
  }
}

/// Una fila compacta por métrica (ícono + etiqueta a la izquierda, valor a
/// la derecha) en vez de la grilla 2x2 anterior: con una sola columna cada
/// fila tiene todo el ancho de la tarjeta disponible, así que el valor no
/// compite por espacio vertical con la etiqueta -- se leen en una sola
/// línea cada una.
class _KpiRow extends StatelessWidget {
  final String valor;
  final String etiqueta;
  final IconData icono;
  final Color color;
  final bool dense;

  const _KpiRow({
    required this.valor,
    required this.etiqueta,
    required this.icono,
    required this.color,
    required this.dense,
  });

  @override
  Widget build(BuildContext context) {
    final badgeSize = AppTheme.scale(context, dense ? 20.0 : 24.0);

    return Container(
      width: double.infinity,
      height: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(
          context,
          dense ? AppTheme.spacing8 : AppTheme.spacing10,
        ),
      ),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(AppTheme.radius10),
      ),
      child: Row(
        children: [
          Container(
            width: badgeSize,
            height: badgeSize,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icono,
              size: AppTheme.scale(context, dense ? 11 : 13),
              color: color,
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Expanded(
            child: Text(
              etiqueta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (dense ? AppTheme.bodySmall : AppTheme.bodyMedium)
                  .copyWith(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Text(
            valor,
            maxLines: 1,
            style: (dense ? AppTheme.bodyMedium : AppTheme.titleSmall).copyWith(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _Mensaje extends StatelessWidget {
  final IconData icono;
  final String texto;

  const _Mensaje({required this.icono, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icono,
            size: AppTheme.scale(context, AppTheme.icon32),
            color: AppTheme.textTertiary,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            texto,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Formato compartido entre la tarjeta y la pantalla de detalle.
///
/// Los nulos del backend significan "no hay nada que medir", no cero: se
/// muestran como guion para no inventarle al negocio un 0% que no calculó.
abstract final class MetricasFormato {
  static const sinDato = '—';

  static String dinero(double valor) => '\$${valor.toStringAsFixed(2)}';

  static String dineroOpcional(double? valor) =>
      valor == null ? sinDato : dinero(valor);

  static String porcentaje(double? tasa) =>
      tasa == null ? sinDato : '${(tasa * 100).round()}%';

  static String duracion(double? segundos) {
    if (segundos == null) return sinDato;
    final minutos = segundos / 60;
    if (minutos < 60) return '${minutos.round()} min';
    final horas = minutos / 60;
    if (horas < 24) return '${horas.toStringAsFixed(1)} h';
    return '${(horas / 24).toStringAsFixed(1)} días';
  }
}
