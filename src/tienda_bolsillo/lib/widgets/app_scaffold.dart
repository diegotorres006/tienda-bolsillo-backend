import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/circle_icon_badge.dart';

/// Estructura base de toda pantalla de la app.
///
/// Existe por un problema concreto: los shells ocultaban su `AppBar` al entrar
/// un nivel (`appBar: depth == 0 ? ... : null`), así que cada pantalla hija
/// tenía que rearmar la suya — 27 pantallas terminaron con una cabecera
/// distinta. Acá la cabecera es parte de la pantalla y siempre está.
///
/// La otra regla que impone: la acción primaria va en [primaryAction], una
/// barra fija al pie que no se puede perder de vista al hacer scroll, en vez
/// de esconderse en un menú de 3 puntos o al final de un formulario largo.
class AppScaffold extends StatelessWidget {
  final String title;

  /// Reemplazo directo del `PopupMenuButton` de 3 puntos que usaban las
  /// pantallas antes de este widget.
  final Widget? filters;

  final Widget body;
  final Widget? primaryAction;

  /// Deben ser secundarias de verdad: si es la acción principal de la
  /// pantalla, va en [primaryAction].
  final List<Widget>? actions;

  final Widget? leading;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final Color? backgroundColor;
  final bool safeArea;

  const AppScaffold({
    super.key,
    required this.title,
    required this.body,
    this.filters,
    this.primaryAction,
    this.actions,
    this.leading,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.safeArea = true,
  });

  @override
  Widget build(BuildContext context) {
    final content = safeArea ? SafeArea(top: false, child: body) : body;

    return Scaffold(
      backgroundColor: backgroundColor ?? AppTheme.white,
      appBar: _AppScaffoldHeader(
        title: title,
        leading: leading,
        actions: actions,
      ),
      body: Column(
        children: [
          if (filters != null) filters!,
          Expanded(child: content),
        ],
      ),
      bottomNavigationBar: _buildBottom(context),
      floatingActionButton: floatingActionButton,
    );
  }

  Widget? _buildBottom(BuildContext context) {
    if (primaryAction == null) return bottomNavigationBar;
    final action = SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing9),
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing12),
        ),
        child: primaryAction,
      ),
    );

    if (bottomNavigationBar == null) {
      return DecoratedBox(
        decoration: const BoxDecoration(
          color: AppTheme.white,
          border: Border(
            top: BorderSide(
              color: AppTheme.border,
              width: AppTheme.cardBorderWidth,
            ),
          ),
        ),
        child: action,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [action, bottomNavigationBar!],
    );
  }
}

class _AppScaffoldHeader extends StatelessWidget
    implements PreferredSizeWidget {
  final String title;
  final Widget? leading;
  final List<Widget>? actions;

  const _AppScaffoldHeader({required this.title, this.leading, this.actions});

  @override
  Size get preferredSize =>
      const Size.fromHeight(kToolbarHeight + AppTheme.cardBorderWidth);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppTheme.white,
      surfaceTintColor: AppTheme.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: AppTheme.textPrimary,
      iconTheme: const IconThemeData(color: AppTheme.textPrimary),
      titleSpacing: 0,
      leading:
          leading ??
          (Navigator.canPop(context)
              ? IconButton(
                  icon: const CircleIconBadge(
                    child: Icon(LucideIcons.chevronLeft),
                  ),
                  tooltip: 'Volver',
                  onPressed: () => Navigator.pop(context),
                )
              : null),
      title: Semantics(
        header: true,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.titleMedium,
        ),
      ),
      actions: actions,
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(AppTheme.cardBorderWidth),
        child: Divider(
          height: AppTheme.cardBorderWidth,
          thickness: AppTheme.cardBorderWidth,
          color: AppTheme.border,
        ),
      ),
    );
  }
}
