import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class PhotoCardBadge extends StatelessWidget {
  final String label;
  final Color color;

  const PhotoCardBadge({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing10),
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: AppTheme.white,
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
