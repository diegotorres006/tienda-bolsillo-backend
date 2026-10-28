import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class IgIconsPill extends StatelessWidget {
  final List<Widget> children;
  final Color color;
  final bool showSeparators;

  const IgIconsPill({
    super.key,
    required this.children,
    this.color = AppTheme.white,
    this.showSeparators = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing12),
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.97),
        // Menos redondeo que una cápsula completa (radiusFull) -- se ve
        // menos "pastilla" sin perder la identidad visual de la barra.
        borderRadius: BorderRadius.circular(AppTheme.radius18),
        boxShadow: AppTheme.shadowSmall,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            // Separador delgado entre cada acción — tipo barra de menú de
            // macOS, sombreado en rojo corporativo en vez de gris neutro,
            // para que se sienta parte de la identidad de la app. La
            // cápsula ya no depende de que cada pantalla arme su propio
            // espaciado/divisor a mano.
            if (i > 0 && showSeparators) ...[
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
              Container(
                width: 1,
                height: AppTheme.scale(context, 22),
                color: AppTheme.primaryColor.withValues(alpha: 0.35),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
            ],
            children[i],
          ],
        ],
      ),
    );
  }
}
