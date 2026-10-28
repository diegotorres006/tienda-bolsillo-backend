import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/utils/delivery_status_flow.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EntregaDetalleEstadoSection extends StatelessWidget {
  final TransaccionResponse transaccion;
  final DeliveryModel entrega;

  const EntregaDetalleEstadoSection({
    super.key,
    required this.transaccion,
    required this.entrega,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Column(
        children: [
          _StatusRow(
            icon: LucideIcons.circleCheckBig,
            label: 'Transacción',
            status: transaccion.estado.label,
            statusColor: _paymentStatusColor(transaccion.estado),
            sub: transaccion.estado == EstadoTransaccion.validada
                ? 'Pago confirmado por el negocio'
                : transaccion.estado == EstadoTransaccion.anulada
                ? 'El comprobante fue rechazado'
                : 'Comprobante enviado / pendiente',
          ),
          Divider(height: 1, color: AppTheme.surfaceSubtle),
          _StatusRow(
            icon: LucideIcons.truck,
            label: 'Entrega',
            status: DeliveryStatusFlow.statusLabel(
              entrega.status,
              entrega.deliveryType,
            ),
            statusColor: _deliveryStatusColor(entrega.status),
            sub: entrega.deliveryType == DeliveryType.store
                ? 'Gestión de retiro en local'
                : 'Gestión de envío a domicilio',
          ),
        ],
      ),
    );
  }

  Color _paymentStatusColor(EstadoTransaccion status) {
    switch (status) {
      case EstadoTransaccion.pendiente:
        return AppTheme.warningColor;
      case EstadoTransaccion.validada:
        return AppTheme.successColor;
      case EstadoTransaccion.anulada:
        return AppTheme.errorColor;
    }
  }

  Color _deliveryStatusColor(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.pendingPreparation:
        return AppTheme.warningColor;
      case DeliveryStatus.inPreparation:
      case DeliveryStatus.readyForPickup:
      case DeliveryStatus.inTransit:
        return AppTheme.primaryColor;
      case DeliveryStatus.delivered:
      case DeliveryStatus.completed:
        return AppTheme.successColor;
      case DeliveryStatus.disputed:
      case DeliveryStatus.incident:
      case DeliveryStatus.cancelled:
        return AppTheme.errorColor;
    }
  }
}

class _StatusRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String status;
  final Color statusColor;
  final String sub;

  const _StatusRow({
    required this.icon,
    required this.label,
    required this.status,
    required this.statusColor,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: AppTheme.icon18, color: statusColor),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 12),
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing7)),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing7),
                        vertical: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(
                          AppTheme.dialogRadius,
                        ),
                      ),
                      child: Text(
                        status,
                        style: TextStyle(
                          fontSize: AppTheme.scaleText(context, 12),
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(sub, style: AppTheme.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
