import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class EstadoChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  final bool bordered;

  const EstadoChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.bordered = false,
  });

  @override
  Widget build(BuildContext context) {
    final horizontalPadding = bordered ? 10.0 : (icon != null ? 7.0 : 6.0);
    final verticalPadding = bordered ? 4.0 : (icon != null ? 3.0 : 2.0);
    final fontSize = bordered || icon != null ? 12.0 : 10.0;
    final radius = bordered
        ? AppTheme.radiusFull
        : (icon != null ? AppTheme.radius6 : AppTheme.radius3);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, horizontalPadding),
        vertical: AppTheme.scale(context, verticalPadding),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(radius),
        border: bordered
            ? Border.all(color: color.withValues(alpha: 0.3))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: AppTheme.scale(context, 11), color: color),
            SizedBox(width: AppTheme.scale(context, 4)),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, fontSize),
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
