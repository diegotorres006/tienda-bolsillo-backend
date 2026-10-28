import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/widgets/search_picker_sheet.dart';

/// `showSingle` selecciona y cierra al tocar; `showMulti` permite varias +
/// botón Confirmar.
///
/// Envuelve [SearchPickerSheet] con las reglas propias de categoría (id,
/// etiqueta y el caso especial "OTRO" → "Otra").
class CategoryPickerSheet {
  const CategoryPickerSheet._();

  static Future<int?> showSingle(
    BuildContext context, {
    required List<CategoriaOption> categorias,
    required Set<int> selectedIds,
    bool isLoading = false,
    String title = '¿Qué tipo de producto buscas?',
  }) {
    return SearchPickerSheet.showSingle<CategoriaOption>(
      context,
      items: categorias,
      idOf: (c) => c.id,
      labelOf: _label,
      selectedIds: selectedIds,
      isLoading: isLoading,
      title: title,
      searchHint: 'Buscar categoría...',
    );
  }

  static Future<Set<int>?> showMulti(
    BuildContext context, {
    required List<CategoriaOption> categorias,
    required Set<int> selectedIds,
    bool isLoading = false,
    String title = 'Actividad comercial',
  }) {
    return SearchPickerSheet.showMulti<CategoriaOption>(
      context,
      items: categorias,
      idOf: (c) => c.id,
      labelOf: _label,
      selectedIds: selectedIds,
      isLoading: isLoading,
      title: title,
      searchHint: 'Buscar categoría...',
    );
  }

  static String _label(CategoriaOption cat) =>
      cat.nombre.trim().toUpperCase() == 'OTRO' ? 'Otra' : cat.nombre;
}
