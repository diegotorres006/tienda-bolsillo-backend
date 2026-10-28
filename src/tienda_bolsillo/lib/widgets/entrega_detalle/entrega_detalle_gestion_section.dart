import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/utils/delivery_status_flow.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EntregaDetalleGestionSection extends StatelessWidget {
  final DeliveryModel entrega;
  final bool processingAction;
  final ValueChanged<DeliveryStatus> onQuickAction;
  final VoidCallback onReportarIncidencia;
  final VoidCallback onCancelarEntrega;

  const EntregaDetalleGestionSection({
    super.key,
    required this.entrega,
    required this.processingAction,
    required this.onQuickAction,
    required this.onReportarIncidencia,
    required this.onCancelarEntrega,
  });

  @override
  Widget build(BuildContext context) {
    // Estados a los que se puede avanzar (0, 1, o 2 si se está resolviendo
    // una incidencia — ej. volver a preparación o marcar listo).
    final available = DeliveryStatusFlow.availableProviderStatuses(
      entrega.deliveryType,
      entrega.status,
    );
    final canReportIncident = DeliveryStatusFlow.canReportIncident(
      entrega.status,
    );
    final canCancel = DeliveryStatusFlow.canCancel(entrega.status);
    final hasNotes = entrega.notes?.trim().isNotEmpty ?? false;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Estado actual: ${DeliveryStatusFlow.statusLabel(entrega.status, entrega.deliveryType)}',
            style: AppTheme.labelSmall,
          ),
          if (available.isNotEmpty) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            if (processingAction)
              const LinearProgressIndicator(color: AppTheme.primaryColor)
            else
              for (final target in available) ...[
                CustomButton(
                  key: ValueKey('quick_action_${target.name}'),
                  text: DeliveryStatusFlow.quickActionLabel(target),
                  onPressed: () => onQuickAction(target),
                ),
                if (target != available.last)
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              ],
          ],
          if (!processingAction && (canReportIncident || canCancel)) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            Row(
              children: [
                if (canReportIncident)
                  Expanded(
                    child: TextButton.icon(
                      onPressed: onReportarIncidencia,
                      icon: const Icon(
                        LucideIcons.triangleAlert,
                        size: AppTheme.icon16,
                      ),
                      label: const Text('Reportar incidencia'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.warningColor,
                      ),
                    ),
                  ),
                if (canReportIncident && canCancel)
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                if (canCancel)
                  Expanded(
                    child: TextButton.icon(
                      onPressed: onCancelarEntrega,
                      icon: const Icon(
                        LucideIcons.xCircle,
                        size: AppTheme.icon16,
                      ),
                      label: const Text('Cancelar entrega'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.errorColor,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (hasNotes) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Divider(height: 1, color: AppTheme.surfaceSubtle),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            const Text('Observaciones', style: AppTheme.labelSmall),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            Text(entrega.notes!, style: AppTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}
