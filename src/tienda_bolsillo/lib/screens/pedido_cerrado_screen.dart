import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Pantalla final del ciclo de vida del pedido — cierre de negocio (proveedor)
/// o cierre de compra (cliente). Se muestra tras enviar la calificación y
/// antes de regresar al inicio. Funciona sin datos opcionales (muestra
/// versión genérica) o con ellos (muestra resumen de lo ocurrido).
class PedidoCerradoScreen extends StatelessWidget {
  final int? transaccionId;
  final String? tituloSolicitud;
  final String? nombreContraparte;
  final double? montoTotal;

  /// Nota que el cliente le dio al proveedor (1-5). Solo se usa para decidir
  /// si mostrar el gancho de "publicar otro pedido" — no se muestra en pantalla.
  final int? counterpartRating;

  const PedidoCerradoScreen({
    super.key,
    this.transaccionId,
    this.tituloSolicitud,
    this.nombreContraparte,
    this.montoTotal,
    this.counterpartRating,
  });

  bool get _isProveedor => SessionService().isProveedor;

  // El cliente recién tuvo una buena experiencia: es el mejor momento para
  // invitarlo a publicar otro pedido, en vez de dejarlo simplemente volver
  // al inicio sin más.
  bool get _showReorderCta => !_isProveedor && (counterpartRating ?? 0) >= 4;

  void _goToHome(BuildContext context) {
    final route = SessionService().isProveedor
        ? AppRoutes.providerLayout
        : AppRoutes.clienteShell;
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil(route, (route) => false);
  }

  void _goToNuevaSolicitud(BuildContext context) {
    // clienteShell (no buscarProducto standalone) para que quede con la
    // barra de navegación (Pídelo/Ofertas/Entrega/Perfil). El shell nuevo
    // arranca por defecto en "Inicio", así que hay que pedirle la tab
    // "Pídelo" explícitamente vía la señal -- se lee recién al montarse
    // (arranque en frío), así que no importa que se emita antes del push.
    context.read<ShellNavigationSignal>().go(
      ShellAudience.cliente,
      ClienteTab.pide,
    );
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil(AppRoutes.clienteShell, (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final hasData =
        tituloSolicitud != null ||
        nombreContraparte != null ||
        montoTotal != null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goToHome(context);
      },
      child: Scaffold(
        backgroundColor: AppTheme.white,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing24),
              AppTheme.scale(context, 40),
              AppTheme.scale(context, AppTheme.spacing24),
              AppTheme.scale(context, 32),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: AppTheme.scale(context, 88),
                  height: AppTheme.scale(context, 88),
                  decoration: BoxDecoration(
                    color: AppTheme.successColor.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isProveedor ? LucideIcons.medal : LucideIcons.partyPopper,
                    size: AppTheme.icon48,
                    color: AppTheme.successColor,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
                Text(
                  _isProveedor ? 'Negocio cerrado' : 'Gracias',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 26),
                    fontWeight: FontWeight.w900,
                    color: AppTheme.textPrimary,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                Text(
                  _isProveedor
                      ? 'El pedido fue completado y calificado.\nGracias por usar tienda bolsillo.'
                      : 'Tu pedido quedó completo y tu opinión ya está registrada.\nGracias por confiar en tienda bolsillo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 14),
                    color: AppTheme.overlayStrong,
                    height: 1.5,
                  ),
                ),

                if (hasData) ...[
                  SizedBox(height: AppTheme.scale(context, 32)),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(
                      AppTheme.scale(context, AppTheme.spacing16),
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceSubtle,
                      borderRadius: BorderRadius.circular(AppTheme.radius10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'RESUMEN DEL PEDIDO',
                          style: AppTheme.overline,
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing14),
                        ),
                        if (montoTotal != null) ...[
                          _SummaryRow(
                            icon: LucideIcons.banknote,
                            label: _isProveedor
                                ? 'Monto recibido'
                                : 'Monto pagado',
                            value: '\$${montoTotal!.toStringAsFixed(2)}',
                            valueColor: AppTheme.successColor,
                            valueBold: true,
                            valueFontSize: 16,
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                        ],
                        if (nombreContraparte != null) ...[
                          _SummaryRow(
                            icon: LucideIcons.user,
                            label: _isProveedor ? 'Cliente' : 'Negocio',
                            value: nombreContraparte!,
                            valueOnOwnLine: true,
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                        ],
                        if (tituloSolicitud != null) ...[
                          _SummaryRow(
                            icon: LucideIcons.shoppingBag,
                            label: 'Pedido',
                            value: tituloSolicitud!,
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                        ],
                        _SummaryRow(
                          icon: LucideIcons.calendar,
                          label: 'Fecha',
                          value: _formatDate(DateTime.now()),
                        ),
                      ],
                    ),
                  ),
                ],

                const Spacer(),

                if (_showReorderCta) ...[
                  CustomButton(
                    text: 'Publicar otro pedido',
                    onPressed: () => _goToNuevaSolicitud(context),
                    height: AppTheme.scale(
                      context,
                      AppTheme.buttonHeightXLarge,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                  TextButton(
                    onPressed: () => _goToHome(context),
                    child: const Text('Volver al inicio'),
                  ),
                ] else
                  CustomButton(
                    text: _isProveedor
                        ? 'Ver mis pedidos activos'
                        : 'Volver al inicio',
                    onPressed: () => _goToHome(context),
                    height: AppTheme.scale(
                      context,
                      AppTheme.buttonHeightXLarge,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    const months = [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }
}

class _SummaryRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final bool valueBold;
  final double valueFontSize;
  // Nombres de negocio/cliente pueden ser largos -- en vez de compartir la
  // fila con el ícono y la etiqueta (donde se truncan rápido), el valor baja
  // a su propia línea de ancho completo.
  final bool valueOnOwnLine;

  const _SummaryRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.valueBold = false,
    this.valueFontSize = 13,
    this.valueOnOwnLine = false,
  });

  @override
  Widget build(BuildContext context) {
    final valueStyle = TextStyle(
      fontSize: valueFontSize,
      fontWeight: valueBold ? FontWeight.w700 : FontWeight.w500,
      color: valueColor ?? AppTheme.textPrimary,
    );

    if (valueOnOwnLine) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: AppTheme.icon15, color: AppTheme.textSecondary),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              Text(
                label,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 13),
                  color: AppTheme.textTertiary,
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          Text(
            value,
            style: valueStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppTheme.icon15, color: AppTheme.textSecondary),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 13),
            color: AppTheme.textTertiary,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: valueStyle,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
