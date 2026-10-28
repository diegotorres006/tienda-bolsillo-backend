import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class NavBadge extends StatelessWidget {
  const NavBadge({super.key, required this.icon, required this.count});

  final Widget icon;
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          top: -AppTheme.scale(context, AppTheme.spacing4),
          right: -AppTheme.scale(context, AppTheme.spacing8),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing4),
              vertical: AppTheme.scale(context, AppTheme.spacing2),
            ),
            decoration: BoxDecoration(
              color: AppTheme.errorColor,
              borderRadius: BorderRadius.circular(AppTheme.radius8),
            ),
            child: Text(
              count > 9 ? '9+' : '$count',
              style: TextStyle(
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 9),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
