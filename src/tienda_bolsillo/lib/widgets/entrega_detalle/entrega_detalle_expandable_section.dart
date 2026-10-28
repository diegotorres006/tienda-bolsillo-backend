import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class EntregaDetalleExpandableSection extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget child;
  final bool initiallyExpanded;

  const EntregaDetalleExpandableSection({
    super.key,
    required this.icon,
    required this.label,
    required this.child,
    this.initiallyExpanded = true,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.white,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing2),
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing2),
          ),
          childrenPadding: EdgeInsets.zero,
          collapsedIconColor: AppTheme.overlayMedium,
          iconColor: AppTheme.overlayMedium,
          leading: Icon(
            icon,
            size: AppTheme.icon18,
            color: AppTheme.overlayMedium,
          ),
          title: Text(label, style: AppTheme.labelSmall),
          children: [
            Divider(height: 1, color: AppTheme.surfaceSubtle),
            child,
          ],
        ),
      ),
    );
  }
}
