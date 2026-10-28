import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/widgets/search_picker_sheet.dart';

class BankPickerSheet {
  const BankPickerSheet._();

  static Future<int?> show(
    BuildContext context, {
    required List<BancoInfo> bancos,
    required int? selectedId,
    bool isLoading = false,
  }) {
    return SearchPickerSheet.showSingle<BancoInfo>(
      context,
      items: bancos,
      idOf: (b) => b.id,
      labelOf: (b) => b.nombreBanco,
      selectedIds: selectedId == null ? const {} : {selectedId},
      isLoading: isLoading,
      title: 'Entidad bancaria',
      searchHint: 'Buscar banco...',
    );
  }
}
