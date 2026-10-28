import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Normaliza texto para comparar sin distinguir tildes ni mayúsculas
/// (p.ej. "bolivar" debe encontrar "Bolívar", "cañar" debe encontrar "Cañar"
/// sin importar la ñ/tilde tecleada).
String _normalizeSearchText(String text) {
  const withAccents = 'áàäâãéèëêíìïîóòöôõúùüûñÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑ';
  const withoutAccents = 'aaaaaeeeeiiiiooooouuuunAAAAAEEEEIIIIOOOOOUUUUN';
  final buffer = StringBuffer();
  for (final char in text.toLowerCase().split('')) {
    final idx = withAccents.indexOf(char);
    buffer.write(idx == -1 ? char : withoutAccents[idx]);
  }
  return buffer.toString();
}

class SearchPickerSheet<T> extends StatefulWidget {
  final List<T> items;
  final bool isLoading;
  final Set<int> selectedIds;
  final bool multiSelect;
  final String title;
  final String searchHint;
  final int Function(T item) idOf;
  final String Function(T item) labelOf;

  const SearchPickerSheet({
    super.key,
    required this.items,
    required this.idOf,
    required this.labelOf,
    required this.title,
    this.isLoading = false,
    this.selectedIds = const {},
    this.multiSelect = false,
    this.searchHint = 'Buscar...',
  });

  static Future<int?> showSingle<T>(
    BuildContext context, {
    required List<T> items,
    required int Function(T item) idOf,
    required String Function(T item) labelOf,
    required Set<int> selectedIds,
    required String title,
    bool isLoading = false,
    String searchHint = 'Buscar...',
  }) {
    return showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SearchPickerSheet<T>(
        items: items,
        idOf: idOf,
        labelOf: labelOf,
        selectedIds: selectedIds,
        isLoading: isLoading,
        title: title,
        searchHint: searchHint,
      ),
    );
  }

  static Future<Set<int>?> showMulti<T>(
    BuildContext context, {
    required List<T> items,
    required int Function(T item) idOf,
    required String Function(T item) labelOf,
    required Set<int> selectedIds,
    required String title,
    bool isLoading = false,
    String searchHint = 'Buscar...',
  }) {
    return showModalBottomSheet<Set<int>?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SearchPickerSheet<T>(
        items: items,
        idOf: idOf,
        labelOf: labelOf,
        selectedIds: selectedIds,
        isLoading: isLoading,
        multiSelect: true,
        title: title,
        searchHint: searchHint,
      ),
    );
  }

  @override
  State<SearchPickerSheet<T>> createState() => _SearchPickerSheetState<T>();
}

class _SearchPickerSheetState<T> extends State<SearchPickerSheet<T>> {
  final _searchCtrl = TextEditingController();
  late Set<int> _tempSelected;

  @override
  void initState() {
    super.initState();
    _tempSelected = Set.of(widget.selectedIds);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _normalizeSearchText(_searchCtrl.text.trim());
    final allItems = widget.items;
    final items = query.isEmpty
        ? allItems
        : allItems
              .where(
                (item) =>
                    _normalizeSearchText(widget.labelOf(item)).contains(query),
              )
              .toList();

    return AppBottomSheet(
      maxHeightFraction: 0.75,
      title: widget.title,
      centerTitle: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Búsqueda
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              0,
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing10),
            ),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
              ),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: widget.searchHint,
                  hintStyle: TextStyle(
                    fontSize: AppTheme.scaleText(context, 14),
                    color: AppTheme.textTertiary,
                  ),
                  prefixIcon: const Icon(
                    LucideIcons.search,
                    size: AppTheme.icon18,
                    color: AppTheme.textTertiary,
                  ),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(
                    vertical: AppTheme.scale(context, AppTheme.spacing10),
                  ),
                  isDense: true,
                ),
                style: TextStyle(fontSize: AppTheme.scaleText(context, 14)),
              ),
            ),
          ),

          // Lista vertical
          Expanded(
            child: widget.isLoading
                ? const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                      strokeWidth: 2,
                    ),
                  )
                : items.isEmpty
                ? Center(
                    child: Text(
                      'Sin resultados',
                      style: TextStyle(
                        color: AppTheme.textTertiary,
                        fontSize: AppTheme.scaleText(context, 14),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.scale(context, AppTheme.spacing16),
                      AppTheme.scale(context, AppTheme.spacing4),
                      AppTheme.scale(context, AppTheme.spacing16),
                      AppTheme.scale(context, AppTheme.spacing24),
                    ),
                    itemCount: items.length,
                    separatorBuilder: (ctx, i) => SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing8),
                    ),
                    itemBuilder: (_, i) {
                      final item = items[i];
                      final id = widget.idOf(item);
                      final isSelected = widget.multiSelect
                          ? _tempSelected.contains(id)
                          : widget.selectedIds.contains(id);
                      final label = widget.labelOf(item);
                      return GestureDetector(
                        onTap: () {
                          if (widget.multiSelect) {
                            setState(() {
                              if (isSelected) {
                                _tempSelected.remove(id);
                              } else {
                                _tempSelected.add(id);
                              }
                            });
                          } else {
                            Navigator.pop(context, isSelected ? null : id);
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          padding: EdgeInsets.symmetric(
                            horizontal: AppTheme.scale(
                              context,
                              AppTheme.spacing16,
                            ),
                            vertical: AppTheme.scale(context, 13),
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppTheme.primaryColor.withValues(alpha: 0.08)
                                : AppTheme.surfaceSubtle,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radius10,
                            ),
                            border: Border.all(
                              color: isSelected
                                  ? AppTheme.primaryColor
                                  : AppTheme.border,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: AppTheme.scaleText(context, 14),
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? AppTheme.primaryColor
                                        : AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                              if (isSelected)
                                const Icon(
                                  LucideIcons.checkCircle,
                                  size: AppTheme.icon18,
                                  color: AppTheme.primaryColor,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          if (widget.multiSelect)
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing8),
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing20),
              ),
              child: CustomButton(
                text: 'Confirmar',
                onPressed: () => Navigator.pop(context, _tempSelected),
              ),
            ),
        ],
      ),
    );
  }
}
