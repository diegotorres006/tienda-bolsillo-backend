import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/pill_action_effect.dart';

class IgIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  final String? label;

  const IgIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.color = AppTheme.white,
    this.size = 28,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = onTap == null ? color.withValues(alpha: 0.4) : color;

    return PillActionEffect(
      onTap: onTap,
      builder: (context, active) {
        final effectiveColor = active ? pillActionPaleRed() : baseColor;
        final iconGlyph = Icon(icon, size: size, color: effectiveColor);

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing6),
            vertical: AppTheme.scale(context, AppTheme.spacing2),
          ),
          child: label == null
              ? iconGlyph
              : SizedBox(
                  width: AppTheme.scale(context, 64),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      iconGlyph,
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      Text(
                        label!,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: effectiveColor,
                          fontSize: AppTheme.scaleText(context, 12),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
