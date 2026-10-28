import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class AppChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final bool showCheckOnSelected;
  final bool enabled;

  const AppChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.showCheckOnSelected = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveSelected = enabled && selected;
    // Fondo lo pinta ChipThemeData.color global (ver AppTheme), no un
    // backgroundColor local — por eso no existe ese parámetro acá.
    final chip = FilterChip(
      label: showCheckOnSelected
          ? _buildLabelWithCheck(context, effectiveSelected)
          : Text(label),
      selected: effectiveSelected,
      onSelected: enabled ? onSelected : null,
      showCheckmark: false,
      labelStyle: AppTheme.bodyMedium.copyWith(
        fontFamily: AppTheme.fontFamily,
        color: effectiveSelected ? AppTheme.white : AppTheme.textSecondary,
        fontWeight: effectiveSelected ? FontWeight.w600 : FontWeight.normal,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing6),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.borderRadiusLarge),
      ),
      side: BorderSide.none,
    );
    return enabled ? chip : Opacity(opacity: 0.5, child: chip);
  }

  Widget _buildLabelWithCheck(BuildContext context, bool selected) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        if (selected) ...[
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
          const Icon(
            LucideIcons.checkCircle,
            size: AppTheme.icon16,
            color: AppTheme.white,
          ),
        ],
      ],
    );
  }
}
