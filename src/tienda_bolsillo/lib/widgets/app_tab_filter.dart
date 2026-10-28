import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class AppTabFilter<T> extends StatelessWidget {
  final List<(T value, String label)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool isScrollable;
  final bool enabled;
  final bool bordered;

  const AppTabFilter({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.isScrollable = false,
    this.enabled = true,
    this.bordered = true,
  });

  @override
  Widget build(BuildContext context) {
    final tabs = options
        .map(
          (o) => _TabItem(
            label: o.$2,
            selected: o.$1 == selected,
            onTap: enabled ? () => onChanged(o.$1) : null,
            expand: !isScrollable,
          ),
        )
        .toList();

    final content = isScrollable
        ? Row(mainAxisSize: MainAxisSize.min, children: tabs)
        : Row(children: tabs);

    final scrollableContent = isScrollable
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: content,
          )
        : content;

    if (!bordered) return scrollableContent;

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.white,
        border: Border(
          bottom: BorderSide(
            color: AppTheme.border,
            width: AppTheme.cardBorderWidth,
          ),
        ),
      ),
      child: scrollableContent,
    );
  }
}

class _TabItem extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool expand;

  const _TabItem({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.expand,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final child = Semantics(
      button: true,
      // Sin esto el lector de pantalla lee las opciones pero no dice en cuál
      // estás parado: el estado activo solo se distinguía por color y peso.
      selected: selected,
      enabled: !disabled,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radius8),
        child: Opacity(
          opacity: disabled ? 0.5 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),

            constraints: BoxConstraints(
              minHeight: AppTheme.scale(context, AppTheme.minTouchTarget),
            ),
            alignment: Alignment.center,
            margin: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing2),
              vertical: AppTheme.scale(context, AppTheme.spacing4),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(
                context,
                expand ? AppTheme.spacing6 : AppTheme.spacing9,
              ),
              vertical: AppTheme.scale(context, AppTheme.spacing2),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppTheme.scaleText(
                  context,
                  AppTheme.tabFilterFontSize,
                ),
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected
                    ? AppTheme.primaryColor
                    : AppTheme.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
    return expand ? Expanded(child: child) : child;
  }
}
