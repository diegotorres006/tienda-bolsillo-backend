import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/suscripcion_model.dart';
import 'package:tienda_bolsillo/service/suscripcion_service.dart';
import 'package:tienda_bolsillo/widgets/app_card.dart';
import 'package:tienda_bolsillo/widgets/icon_badge.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Pantalla "Suscripciones" del proveedor: muestra el plan contratado (o
/// Freemium) con su estado y tiempo restante. Es solo informativa: no enlaza
/// a mecanismos de compra externos (App Store guideline 3.1.1) — solo
/// consulta el estado (ver GET /pagos/mi-suscripcion).
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  final _service = SuscripcionService();
  SuscripcionModel? _suscripcion;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final suscripcion = await _service.getMiSuscripcion();
      if (!mounted) return;
      setState(() {
        _suscripcion = suscripcion;
        _loading = false;
      });
    } on SuscripcionException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar tu suscripción.';
        _loading = false;
      });
    }
  }

  Color _estadoColor(String estado) {
    switch (estado) {
      case 'ACTIVA':
        return AppTheme.secondaryColor;
      case 'PERIODO_GRACIA':
      case 'PENDIENTE_PAGO':
        return AppTheme.warningColor;
      case 'VENCIDA':
        return AppTheme.errorColor;
      default:
        return AppTheme.textTertiary;
    }
  }

  String _estadoLabel(String estado) {
    switch (estado) {
      case 'ACTIVA':
        return 'Activo';
      case 'PERIODO_GRACIA':
        return 'Período de gracia';
      case 'PENDIENTE_PAGO':
        return 'Pago pendiente';
      case 'VENCIDA':
        return 'Vencido';
      case 'CANCELADA':
        return 'Cancelado';
      default:
        return estado;
    }
  }

  String _diasRestantesLabel(int dias) {
    if (dias <= 0) return 'Vence hoy';
    if (dias == 1) return '1 día';
    return '$dias días';
  }

  String _formatFecha(DateTime dt) =>
      DateFormat('d MMM yyyy', 'es').format(dt.toLocal());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: const SimpleAppBar(
        title: 'Suscripciones',
        showBottomDivider: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : _error != null
          ? _buildError(context)
          : _buildContent(context),
    );
  }

  Widget _buildError(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon48,
              color: AppTheme.primaryColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: AppTheme.bodyMedium.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
            ElevatedButton.icon(
              onPressed: _load,
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final s = _suscripcion;

    return SingleChildScrollView(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing15)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s != null) _buildPlanCard(context, s),
        ],
      ),
    );
  }

  Widget _buildPlanCard(BuildContext context, SuscripcionModel s) {
    final estadoColor = _estadoColor(s.estado);
    final estadoLabel = _estadoLabel(s.estado);
    final vencida = s.estado == 'VENCIDA';

    return AppCard(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(
                icon: s.esFreemium ? LucideIcons.gift : LucideIcons.crown,
                color: s.esFreemium
                    ? AppTheme.infoColor
                    : AppTheme.primaryColor,
                size: AppTheme.icon36,
                iconSize: AppTheme.icon20,
                borderRadius: AppTheme.radius8,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Plan ${s.planNombre}', style: AppTheme.titleLarge),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: AppTheme.scale(context, 7),
                          height: AppTheme.scale(context, 7),
                          decoration: BoxDecoration(
                            color: estadoColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        Text(
                          estadoLabel,
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            fontWeight: FontWeight.w600,
                            color: estadoColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
          if (s.fechaVencimiento != null)
            _infoRow(
              context,
              icon: LucideIcons.calendar,
              label: vencida ? 'Venció el' : 'Vence el',
              value: _formatFecha(s.fechaVencimiento!),
            ),
          if (s.diasRestantes != null && !vencida) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            _infoRow(
              context,
              icon: LucideIcons.clock,
              label: 'Tiempo restante',
              value: _diasRestantesLabel(s.diasRestantes!),
            ),
          ],
          if (s.avisoUmbral != null)
            Padding(
              padding: EdgeInsets.only(
                top: AppTheme.scale(context, AppTheme.spacing9),
              ),
              child: _banner(
                context,
                icon: LucideIcons.triangleAlert,
                background: AppTheme.warningBackground,
                border: AppTheme.border,
                iconColor: AppTheme.warningColor,
                textColor: AppTheme.warningColor,
                message:
                    'Tu plan vence en ${s.avisoUmbral} '
                    '${s.avisoUmbral == 1 ? 'día' : 'días'}.',
              ),
            )
          else if (vencida)
            Padding(
              padding: EdgeInsets.only(
                top: AppTheme.scale(context, AppTheme.spacing9),
              ),
              child: _banner(
                context,
                icon: LucideIcons.triangleAlert,
                background: AppTheme.errorBackground,
                border: AppTheme.border,
                iconColor: AppTheme.errorColor,
                textColor: AppTheme.errorColor,
                message:
                    'Tu plan venció.',
              ),
            ),
        ],
      ),
    );
  }

  Widget _infoRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      children: [
        Icon(icon, size: AppTheme.icon16, color: AppTheme.textTertiary),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 13),
            color: AppTheme.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 13),
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _banner(
    BuildContext context, {
    required IconData icon,
    required Color background,
    required Color border,
    required Color iconColor,
    required Color textColor,
    required String message,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing9)),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppTheme.icon16, color: iconColor),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Expanded(
            child: Text(
              message,
              textAlign: TextAlign.justify,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: textColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
