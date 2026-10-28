import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_model.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ListaProductosOferta extends StatelessWidget {
  final List<ProductoOferta> productos;
  final Function(int) onEliminar;
  final Function(int, ProductoOferta) onEditar;

  const ListaProductosOferta({
    super.key,
    required this.productos,
    required this.onEliminar,
    required this.onEditar,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(productos.length, (index) {
        final producto = productos[index];
        final cantidad = producto.cantidad ?? 1;
        final isLast = index == productos.length - 1;

        return Column(
          children: [
            InkWell(
              onTap: () => onEditar(index, producto),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing16),
                  vertical: AppTheme.scale(context, AppTheme.spacing12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(producto.nombre, style: AppTheme.label),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing2),
                          ),
                          Text(
                            '$cantidad ${cantidad == 1 ? 'unidad' : 'unidades'}'
                            ' · \$${producto.precioUnitario.toStringAsFixed(2)} c/u',
                            style: AppTheme.caption,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '\$${producto.total.toStringAsFixed(2)}',
                      style: AppTheme.label,
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                    GestureDetector(
                      onTap: () => _confirmarEliminar(context, index),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: AppTheme.scale(context, AppTheme.spacing12),
                        ),
                        child: Icon(
                          LucideIcons.trash2,
                          size: AppTheme.icon18,
                          color: AppTheme.overlayMedium,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!isLast)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: AppTheme.surfaceSubtle,
              ),
          ],
        );
      }),
    );
  }

  Future<void> _confirmarEliminar(BuildContext context, int index) async {
    final confirm = await AppDialog.warn(
      context,
      title: 'Eliminar producto',
      message: '¿Estás seguro de que deseas eliminar este producto?',
      confirmLabel: 'Eliminar',
    );
    if (confirm == true) {
      onEliminar(index);
    }
  }
}
