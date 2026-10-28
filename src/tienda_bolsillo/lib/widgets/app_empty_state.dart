import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final Color? iconColor;
  final bool circleBackground;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.iconColor,
    this.circleBackground = true,
  });

  @override
  Widget build(BuildContext context) {
    final color = iconColor ?? AppTheme.primaryColor;

    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing30)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            circleBackground
                ? Container(
                    width: AppTheme.scale(
                      context,
                      AppTheme.emptyStateIconCircle,
                    ),
                    height: AppTheme.scale(
                      context,
                      AppTheme.emptyStateIconCircle,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      icon,
                      size: AppTheme.scale(context, AppTheme.icon40),
                      color: color.withValues(alpha: 0.5),
                    ),
                  )
                : Icon(
                    icon,
                    size: AppTheme.scale(context, AppTheme.icon48),
                    color: AppTheme.textSecondary,
                  ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing15)),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTheme.titleMedium,
            ),
            if (subtitle != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: AppTheme.label,
              ),
            ],
            if (action != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
