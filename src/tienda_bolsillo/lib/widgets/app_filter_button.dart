import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/circle_icon_badge.dart';

/// [selected] es `null` para una acción simple sin estado de filtro (uso
/// de callers, no cambia el render: acá `null` y `false` se tratan igual).
class AppFilterOption {
  final String label;
  final bool? selected;
  final VoidCallback onTap;
  final bool enabled;
  final IconData? icon;

  const AppFilterOption({
    required this.label,
    this.selected,
    required this.onTap,
    this.enabled = true,
    this.icon,
  });
}

class AppFilterGroup {
  final String? title;
  final List<AppFilterOption> options;

  const AppFilterGroup({this.title, required this.options});
}

class AppFilterButton extends StatelessWidget {
  final List<AppFilterGroup> groups;

  /// El caller pasa `true` cuando algún filtro seleccionado ya no es el
  /// que aplica por defecto.
  final bool active;

  const AppFilterButton({super.key, required this.groups, this.active = false});

  @override
  Widget build(BuildContext context) {
    final flatOptions = [for (final group in groups) ...group.options];

    return PopupMenuButton<int>(
      tooltip: 'Filtros',
      constraints: BoxConstraints.tightFor(
        width: AppTheme.scale(context, AppTheme.filterMenuWidth),
      ),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const CircleIconBadge(child: Icon(LucideIcons.ellipsisVertical)),
          if (active)
            Positioned(
              top: -AppTheme.scale(context, 2),
              right: -AppTheme.scale(context, 2),
              child: Container(
                width: AppTheme.scale(context, AppTheme.filterActiveDotSize),
                height: AppTheme.scale(context, AppTheme.filterActiveDotSize),
                decoration: const BoxDecoration(
                  color: AppTheme.errorColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
      onSelected: (index) => flatOptions[index].onTap(),
      itemBuilder: (context) {
        final entries = <PopupMenuEntry<int>>[];
        var index = 0;
        for (var g = 0; g < groups.length; g++) {
          final group = groups[g];
          if (g > 0) entries.add(const PopupMenuDivider());
          if (group.title != null) {
            entries.add(
              PopupMenuItem<int>(
                enabled: false,
                child: Text(
                  group.title!,
                  style: AppTheme.captionStrong.copyWith(
                    color: AppTheme.textTertiary,
                  ),
                ),
              ),
            );
          }
          for (final option in group.options) {
            final isSelected = option.selected == true;
            entries.add(
              PopupMenuItem<int>(
                value: index,
                enabled: option.enabled,
                child: Row(
                  children: [
                    if (option.icon != null) ...[
                      Icon(
                        option.icon,
                        size: AppTheme.scale(context, AppTheme.icon18),
                        color: isSelected
                            ? AppTheme.primaryColor
                            : AppTheme.textSecondary,
                      ),
                      SizedBox(
                        width: AppTheme.scale(context, AppTheme.spacing9),
                      ),
                    ],
                    Expanded(
                      child: Text(
                        option.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: isSelected
                            ? TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primaryColor,
                              )
                            : null,
                      ),
                    ),
                    if (isSelected)
                      Icon(
                        LucideIcons.check,
                        size: AppTheme.scale(context, AppTheme.icon18),
                        color: AppTheme.primaryColor,
                      ),
                  ],
                ),
              ),
            );
            index++;
          }
        }
        return entries;
      },
    );
  }
}
