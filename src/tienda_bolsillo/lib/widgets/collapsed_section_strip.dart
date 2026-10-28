import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Franja que reemplaza a una sección oculta (ej. métricas del home de
/// proveedor): una banda superior oscurecida con la flecha, centrada y
/// pequeña, y debajo la etiqueta para volver a mostrarla. Pensado para no
/// ocupar el alto de la sección completa -- el padre debe dejar de envolver
/// el contenido colapsado en `Expanded` para que el espacio libre se lo
/// lleve otro elemento (ver `ProviderHomeScreen._buildMetricasColapsada`).
class CollapsedSectionStrip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final IconData icon;

  const CollapsedSectionStrip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = LucideIcons.chevronUp,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius10),
      child: Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppTheme.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          border: Border.all(color: AppTheme.border, width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              color: AppTheme.black.withValues(alpha: 0.06),
              padding: EdgeInsets.symmetric(
                vertical: AppTheme.scale(context, AppTheme.spacing6),
              ),
              child: Icon(
                icon,
                size: AppTheme.scale(context, AppTheme.icon18),
                color: AppTheme.textTertiary,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: AppTheme.scale(context, AppTheme.spacing8),
              ),
              child: Text(label, style: AppTheme.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}
