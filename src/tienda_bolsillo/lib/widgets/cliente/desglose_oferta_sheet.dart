import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';

/// Detalle de productos/cantidades/precios que el proveedor cargó al armar
/// la oferta con desglose.
///
/// [detallesPrecargados] evita un fetch redundante cuando el caller ya tiene
/// la oferta completa en memoria (ej. la vista previa antes de aceptar). Si
/// se omite, se pide bajo demanda por [ofertaId] -- caso de la pantalla de
/// pago, que usa la lista liviana de "pedidos por pagar" (pensada para
/// evitar N+1) y no trae el desglose.
Future<void> showDesgloseOfertaSheet(
  BuildContext context, {
  required int ofertaId,
  List<DetalleOferta>? detallesPrecargados,
  double? costoEnvioPrecargado,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _DesgloseOfertaSheet(
      ofertaId: ofertaId,
      detallesPrecargados: detallesPrecargados,
      costoEnvioPrecargado: costoEnvioPrecargado,
    ),
  );
}

/// Chip "Ver desglose" que abre [showDesgloseOfertaSheet] al tocarlo.
/// [detalles]/[costoEnvio], si se pasan, evitan el fetch (ver esa función).
class VerDesgloseChip extends StatelessWidget {
  final int ofertaId;
  final List<DetalleOferta>? detalles;
  final double? costoEnvio;

  const VerDesgloseChip({
    super.key,
    required this.ofertaId,
    this.detalles,
    this.costoEnvio,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => showDesgloseOfertaSheet(
        context,
        ofertaId: ofertaId,
        detallesPrecargados: detalles,
        costoEnvioPrecargado: costoEnvio,
      ),
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing10),
          vertical: AppTheme.scale(context, AppTheme.spacing4),
        ),
        decoration: BoxDecoration(
          color: AppTheme.primaryColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: Border.all(
            color: AppTheme.primaryColor.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.receipt,
              size: AppTheme.icon14,
              color: AppTheme.primaryColor,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
            Text(
              'Ver desglose',
              style: AppTheme.caption.copyWith(
                color: AppTheme.primaryColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesgloseOfertaSheet extends StatefulWidget {
  final int ofertaId;
  final List<DetalleOferta>? detallesPrecargados;
  final double? costoEnvioPrecargado;

  const _DesgloseOfertaSheet({
    required this.ofertaId,
    this.detallesPrecargados,
    this.costoEnvioPrecargado,
  });

  @override
  State<_DesgloseOfertaSheet> createState() => _DesgloseOfertaSheetState();
}

/// [detalles] con [costoEnvio] -- el recargo de envío a domicilio de la
/// oferta, si ofreció esa modalidad, para mostrarlo como línea aparte antes
/// del total (no es parte del desglose de productos en sí).
typedef _Desglose = ({List<DetalleOferta> detalles, double? costoEnvio});

class _DesgloseOfertaSheetState extends State<_DesgloseOfertaSheet> {
  OfertaService? _service;
  late final Future<_Desglose> _future;

  @override
  void initState() {
    super.initState();
    final precargados = widget.detallesPrecargados;
    if (precargados != null) {
      _future = Future.value((
        detalles: precargados,
        costoEnvio: widget.costoEnvioPrecargado,
      ));
    } else {
      final service = OfertaService();
      _service = service;
      _future = service
          .getOfferById(widget.ofertaId)
          .then(
            (oferta) => (
              detalles: oferta.detalles,
              costoEnvio: oferta.logistica.envioDomicilio?.recargo,
            ),
          );
    }
  }

  @override
  void dispose() {
    _service?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing16),
              vertical: AppTheme.scale(context, AppTheme.spacing12),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.receipt, color: AppTheme.primaryColor),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                Expanded(
                  child: Text(
                    'Desglose de la oferta',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 16),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.border),
          Expanded(
            child: FutureBuilder<_Desglose>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(
                        AppTheme.scale(context, AppTheme.spacing16),
                      ),
                      child: Text(
                        'No se pudo cargar el desglose. Intenta de nuevo.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.errorColor),
                      ),
                    ),
                  );
                }

                final detalles = snapshot.data?.detalles ?? const [];
                final costoEnvio = snapshot.data?.costoEnvio;
                if (detalles.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(
                        AppTheme.scale(context, AppTheme.spacing16),
                      ),
                      child: Text(
                        'Esta oferta no tiene un desglose de productos.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    ),
                  );
                }

                final subtotal = detalles.fold<double>(
                  0,
                  (sum, d) => sum + (d.subtotalLinea ?? 0),
                );
                final total = subtotal + (costoEnvio ?? 0);

                return ListView(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing16),
                  ),
                  children: [
                    for (final detalle in detalles)
                      _DetalleTile(detalle: detalle),
                    if (costoEnvio != null && costoEnvio > 0)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: AppTheme.scale(context, AppTheme.spacing12),
                        ),
                        child: Row(
                          children: [
                            Text('Envío a domicilio', style: AppTheme.label),
                            const Spacer(),
                            Text(
                              '+\$${costoEnvio.toStringAsFixed(2)}',
                              style: AppTheme.label,
                            ),
                          ],
                        ),
                      ),
                    Divider(color: AppTheme.border),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      child: Row(
                        children: [
                          Text('Total', style: AppTheme.label),
                          const Spacer(),
                          Text(
                            '\$${total.toStringAsFixed(2)}',
                            style: AppTheme.label.copyWith(
                              color: AppTheme.primaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DetalleTile extends StatelessWidget {
  final DetalleOferta detalle;

  const _DetalleTile({required this.detalle});

  @override
  Widget build(BuildContext context) {
    final cantidad = detalle.cantidad ?? 1;
    final precioUnitario = detalle.precioUnitario ?? 0;
    final subtotal = detalle.subtotalLinea ?? (precioUnitario * cantidad);

    return Container(
      margin: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing12),
      ),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.borderRadius),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detalle.nombreProducto ?? 'Producto',
                  style: AppTheme.label,
                ),
                if (detalle.descripcionProducto != null &&
                    detalle.descripcionProducto!.isNotEmpty) ...[
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                  Text(detalle.descripcionProducto!, style: AppTheme.caption),
                ],
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  '$cantidad ${cantidad == 1 ? 'unidad' : 'unidades'}'
                  ' · \$${precioUnitario.toStringAsFixed(2)} c/u',
                  style: AppTheme.caption,
                ),
              ],
            ),
          ),
          Text('\$${subtotal.toStringAsFixed(2)}', style: AppTheme.label),
        ],
      ),
    );
  }
}
