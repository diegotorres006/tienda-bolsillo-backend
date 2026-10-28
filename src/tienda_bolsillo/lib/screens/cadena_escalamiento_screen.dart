import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/traspaso_model.dart';
import 'package:tienda_bolsillo/service/traspaso_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';

/// Orden en que se ofrece un traslado sin confirmar al siguiente local.
/// Solo el dueño puede reordenarla.
class CadenaEscalamientoScreen extends StatefulWidget {
  const CadenaEscalamientoScreen({super.key});

  @override
  State<CadenaEscalamientoScreen> createState() =>
      _CadenaEscalamientoScreenState();
}

class _CadenaEscalamientoScreenState extends State<CadenaEscalamientoScreen> {
  late final TraspasoService _service;
  Future<List<CadenaEscalamientoItem>>? _future;
  List<CadenaEscalamientoItem>? _items;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _service = TraspasoService();
    _load();
  }

  void _load() {
    final future = _service.getCadenaEscalamiento();
    setState(() {
      _future = future;
      _items = null;
    });
    future.then((items) {
      if (mounted) setState(() => _items = List.of(items));
    });
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  void _reorder(int oldIndex, int newIndex) {
    // onReorderItem ya entrega newIndex ajustado: no restar 1 acá.
    setState(() {
      final items = _items!;
      final item = items.removeAt(oldIndex);
      items.insert(newIndex, item);
    });
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    try {
      final actualizado = await _service.setCadenaEscalamiento(
        _items!.map((i) => i.localId).toList(),
      );
      if (!mounted) return;
      setState(() => _items = List.of(actualizado));
      await AppDialog.success(
        context,
        title: 'Orden guardado',
        message: 'Los traslados sin confirmar avanzarán en este orden.',
      );
    } on TraspasoException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo guardar',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Orden de traslado automático'),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: FutureBuilder<List<CadenaEscalamientoItem>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting ||
              _items == null) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                '${snapshot.error}',
                style: const TextStyle(color: AppTheme.errorColor),
              ),
            );
          }

          final items = _items!;
          if (items.isEmpty) {
            return Center(
              child: Text(
                'Todavía no tienes locales registrados.',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            );
          }

          return Column(
            children: [
              Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing16),
                ),
                child: Text(
                  'Cuando un local no confirma un traslado en 10 minutos, se '
                  'le propone al siguiente de esta lista. Mantén presionado '
                  'y arrastra para reordenar.',
                  style: TextStyle(color: AppTheme.textSecondary),
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing16),
                  ),
                  itemCount: items.length,
                  onReorderItem: _reorder,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Container(
                      key: ValueKey(item.localId),
                      margin: EdgeInsets.only(
                        bottom: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.white,
                        border: Border.all(color: AppTheme.border),
                        borderRadius: BorderRadius.circular(
                          AppTheme.borderRadius,
                        ),
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: AppTheme.surfaceSubtle,
                          child: Text('${index + 1}'),
                        ),
                        title: Text(item.localNombre),
                        trailing: const Icon(LucideIcons.gripVertical),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing16),
                ),
                child: CustomButton(
                  text: 'Guardar orden',
                  isLoading: _guardando,
                  onPressed: _guardar,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
