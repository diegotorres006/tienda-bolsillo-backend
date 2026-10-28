import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class EntregaDetalleResumenSection extends StatelessWidget {
  final OfertaResponse? oferta;

  const EntregaDetalleResumenSection({super.key, required this.oferta});

  @override
  Widget build(BuildContext context) {
    final pedido = oferta;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pedido == null)
            const Text('Sin detalle de productos', style: AppTheme.bodyMuted)
          else ...[
            if (pedido.descripcion.isNotEmpty) ...[
              Text(
                pedido.descripcion,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.overlayStrong,
                  height: 1.5,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              Divider(height: 1, color: AppTheme.surfaceSubtle),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ],
            if (pedido.detalles.isEmpty)
              const Text('Sin detalle de productos', style: AppTheme.bodyMuted)
            else
              ...pedido.detalles.asMap().entries.map((entry) {
                final index = entry.key;
                final detalle = entry.value;
                final cantidad = detalle.cantidad ?? 0;
                final subtotal = detalle.subtotalLinea ?? 0.0;
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                detalle.nombreProducto ?? 'Producto',
                                style: AppTheme.label,
                              ),
                              Text(
                                '$cantidad unidad${cantidad != 1 ? "es" : ""}',
                                style: TextStyle(
                                  fontSize: AppTheme.scaleText(context, 12),
                                  color: AppTheme.overlayMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '\$${subtotal.toStringAsFixed(2)}',
                          style: AppTheme.label,
                        ),
                      ],
                    ),
                    if (index < pedido.detalles.length - 1)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        child: Divider(
                          height: 1,
                          color: AppTheme.surfaceSubtle,
                        ),
                      )
                    else
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                  ],
                );
              }),
            Divider(height: 1, color: AppTheme.border),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            Row(
              children: [
                Text(
                  'Subtotal productos',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 14),
                    color: AppTheme.overlayStrong,
                  ),
                ),
                const Spacer(),
                Text(
                  '\$${pedido.subtotalProductos.toStringAsFixed(2)}',
                  style: AppTheme.label,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
