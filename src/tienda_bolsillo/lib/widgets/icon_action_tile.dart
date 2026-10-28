import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/icon_badge.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class IconActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final int badge;

  const IconActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.textPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing16),
          vertical: AppTheme.scale(context, AppTheme.spacing14),
        ),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconBadge(
                  icon: icon,
                  color: color ?? AppTheme.primaryColor,
                  size: AppTheme.icon36,
                  iconSize: AppTheme.icon19,
                  alpha: 0.09,
                  borderRadius: AppTheme.radius8,
                ),
                if (badge > 0)
                  Positioned(
                    top: -AppTheme.scale(context, AppTheme.spacing4),
                    right: -AppTheme.scale(context, AppTheme.spacing4),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing4),
                        vertical: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryColor,
                        borderRadius: BorderRadius.circular(AppTheme.radius6),
                      ),
                      child: Text(
                        badge > 99 ? '99+' : badge.toString(),
                        style: TextStyle(
                          color: AppTheme.white,
                          fontSize: AppTheme.scaleText(context, 9),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing14)),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: c,
                  fontSize: AppTheme.scaleText(context, 15),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              color: AppTheme.textTertiary,
              size: AppTheme.icon20,
            ),
          ],
        ),
      ),
    );
  }
}
