import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final double iconSize;
  final double alpha;
  final double borderRadius;

  const IconBadge({
    super.key,
    required this.icon,
    this.color = AppTheme.secondaryColor,
    this.size = 28,
    this.iconSize = AppTheme.icon14,
    this.alpha = 0.12,
    this.borderRadius = AppTheme.radius6,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(icon, size: iconSize, color: color),
    );
  }
}
