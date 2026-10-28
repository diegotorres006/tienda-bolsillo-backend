import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class AppBottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<BottomNavigationBarItem> items;

  final bool dark;

  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: dark ? AppTheme.overlayStrong : AppTheme.white,
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: AppTheme.black.withValues(alpha: 0.1),
                  blurRadius: 10,
                  offset: const Offset(0, -5),
                ),
              ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: AppTheme.scale(context, 56),
          child: Row(
            children: List.generate(items.length, (i) {
              final selected = i == currentIndex;
              final item = items[i];
              return Expanded(
                child: _NavTapTarget(
                  icon: selected ? (item.activeIcon) : item.icon,
                  label: item.label ?? '',
                  selected: selected,
                  dark: dark,
                  onTap: () => onTap(i),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _NavTapTarget extends StatelessWidget {
  final Widget icon;
  final String label;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  const _NavTapTarget({
    required this.icon,
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? AppTheme.primaryColor
        : (dark ? AppTheme.onDarkStrong : AppTheme.textSecondary);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTheme.merge(
            data: IconThemeData(
              color: color,
              size: AppTheme.scale(context, 20),
            ),
            child: icon,
          ),
          SizedBox(height: AppTheme.scale(context, 2)),
          Text(
            label,
            style:
                (selected
                        ? AppTheme.navLabelSelected
                        : AppTheme.navLabelUnselected)
                    .copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
