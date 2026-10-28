import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class SheetDragHandle extends StatelessWidget {
  const SheetDragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: EdgeInsets.only(
          top: AppTheme.scale(context, AppTheme.spacing12),
          bottom: AppTheme.scale(context, AppTheme.spacing8),
        ),
        width: AppTheme.scale(context, 40),
        height: AppTheme.scale(context, 4),
        decoration: BoxDecoration(
          color: AppTheme.border,
          borderRadius: BorderRadius.circular(AppTheme.radius2),
        ),
      ),
    );
  }
}

/// No reemplaza la llamada a `showModalBottomSheet` — solo envuelve el
/// contenido, hay que abrirlo con ese método.
class AppBottomSheet extends StatelessWidget {
  final String? title;
  final Widget child;
  final double maxHeightFraction;
  final EdgeInsetsGeometry titlePadding;
  final Color backgroundColor;
  final bool centerTitle;

  const AppBottomSheet({
    super.key,
    this.title,
    required this.child,
    this.maxHeightFraction = 0.9,
    this.titlePadding = const EdgeInsets.fromLTRB(20, 4, 20, 4),
    this.backgroundColor = AppTheme.white,
    this.centerTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * maxHeightFraction,
      ),
      // Material (no Container/DecoratedBox): un DecoratedBox opaco tapa
      // el ripple de los ListTile/SwitchListTile del contenido.
      child: Material(
        color: backgroundColor,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetDragHandle(),
              if (title != null)
                Padding(
                  padding: titlePadding,
                  child: Text(
                    title!,
                    textAlign: centerTitle ? TextAlign.center : TextAlign.start,
                    style: AppTheme.titleSmall,
                  ),
                ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
