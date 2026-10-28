import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool outlined;
  final VoidCallback? onTap;
  final String? semanticLabel;

  final Color? backgroundColor;

  const AppCard({
    super.key,
    required this.child,
    this.padding,
    this.outlined = false,
    this.onTap,
    this.semanticLabel,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.dialogRadius);
    final color =
        backgroundColor ?? (outlined ? AppTheme.white : AppTheme.surfaceSubtle);

    final decoration = BoxDecoration(
      color: color,
      borderRadius: radius,
      border: outlined
          ? Border.all(color: AppTheme.border, width: AppTheme.cardBorderWidth)
          : null,
    );

    if (onTap == null) {
      return Container(padding: padding, decoration: decoration, child: child);
    }

    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: color,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Ink(
            decoration: decoration,
            child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
          ),
        ),
      ),
    );
  }
}
