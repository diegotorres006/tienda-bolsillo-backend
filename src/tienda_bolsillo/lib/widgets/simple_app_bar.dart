import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/widgets/circle_icon_badge.dart';

class SimpleAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? title;
  final Widget? leading;
  final List<Widget>? actions;

  final bool showBottomDivider;

  const SimpleAppBar({
    super.key,
    this.title,
    this.leading,
    this.actions,
    this.showBottomDivider = false,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (showBottomDivider ? 1 : 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppTheme.white,
      elevation: 0,
      foregroundColor: AppTheme.textPrimary,
      iconTheme: const IconThemeData(color: AppTheme.textPrimary),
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
      title: title != null ? Text(title!, style: AppTheme.titleMedium) : null,
      actions: actions,
      bottom: showBottomDivider
          ? const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, color: AppTheme.border),
            )
          : null,
    );
  }
}
