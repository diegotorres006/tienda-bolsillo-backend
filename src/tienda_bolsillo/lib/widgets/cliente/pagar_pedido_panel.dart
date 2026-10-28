import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/transaccion_controller.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/cuenta_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/utils/cliente_nivel_gate.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/cliente/desglose_oferta_sheet.dart';
import 'package:tienda_bolsillo/widgets/cliente/ver_oferta_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';

/// Paga un pedido que ya fue aceptado y confirmado.
///
/// Existe aparte del panel de aceptar porque desde que el proveedor confirma
/// a mano, aceptar y pagar dejaron de ser el mismo instante: el cliente
/// vuelve más tarde, cuando le avisamos que ya puede pagar.
Future<bool?> showPagarPedidoPanel(
  BuildContext context, {
  required OfertaPendientePagoItem pedido,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _PagarPedidoPanel(pedido: pedido),
  );
}

class _PagarPedidoPanel extends StatefulWidget {
  final OfertaPendientePagoItem pedido;

  const _PagarPedidoPanel({required this.pedido});

  @override
  State<_PagarPedidoPanel> createState() => _PagarPedidoPanelState();
}

class _PagarPedidoPanelState extends State<_PagarPedidoPanel> {
  final _cuentaService = CuentaService();
  final _transaccionService = TransaccionService();
  final _controller = TransaccionController();

  /// Si el pedido ya tuvo un pago rechazado, hay que reenviar sobre esa
  /// transacción en vez de crear otra: el backend solo admite una por orden.
  TransaccionResponse? _previa;

  List<CuentaInfo> _cuentas = [];
  CuentaInfo? _selectedCuenta;
  File? _comprobante;
  bool _cargando = true;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _cuentaService.dispose();
    _transaccionService.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    // El pago anterior, si existe, trae el motivo del rechazo y define si
    // esto es un envío nuevo o un reenvío.
    try {
      _previa = await _transaccionService.getTransaccionByOrden(
        widget.pedido.ofertaId,
      );
    } catch (_) {
      _previa = null;
    }

    try {
      final cuentas = await _cuentaService.getCuentasByProveedor(
        widget.pedido.proveedorId,
      );
      if (!mounted) return;
      setState(() {
        _cuentas = cuentas;
        _selectedCuenta = cuentas.isNotEmpty ? cuentas.first : null;
        _cargando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar las cuentas del negocio.';
      });
    }
  }

  Future<void> _elegirComprobante() async {
    final source = await showImageSourceSheet(context);
    if (source == null) return;
    try {
      final picked = await ImageCompressionService.pickOne(
        source: source,
        preset: ImagePreset.comprobante,
      );
      if (picked == null) return;
      final file = picked.file;
      final ok = await _controller.setComprobanteImage(file);
      if (!mounted) return;
      setState(() {
        _comprobante = ok ? file : null;
        _error = ok
            ? null
            : 'No se pudo procesar la imagen. Intenta seleccionarla de nuevo.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo abrir la imagen.');
    }
  }

  Future<void> _pagar() async {
    if (!await ensureClienteNivelAprobado(context)) return;
    if (!mounted) return;

    if (_selectedCuenta == null) {
      setState(() => _error = 'Selecciona una cuenta bancaria de destino.');
      return;
    }
    if (_comprobante == null || _controller.comprobanteBase64 == null) {
      setState(() => _error = 'Adjunta la foto del comprobante de pago.');
      return;
    }

    setState(() {
      _enviando = true;
      _error = null;
    });

    _controller.setProveedorId(widget.pedido.proveedorId);
    _controller.setMonto(widget.pedido.montoTotal);
    _controller.setOrdenId(widget.pedido.ofertaId);
    _controller.setCuentaDestinoId(_selectedCuenta!.id);

    final previa = _previa;
    final ok = previa != null
        ? await _controller.updateTransaccion(previa.id)
        : await _controller.createTransaccion();
    if (!mounted) return;

    if (ok) {
      Navigator.pop(context, true);
      return;
    }

    setState(() {
      _enviando = false;
      // El motivo real del backend: si el pedido dejó de estar disponible o
      // el monto no cuadra, el cliente necesita saber cuál de las dos.
      _error = _controller.errorMessage ?? 'No se pudo registrar el pago.';
    });
  }

  @override
  Widget build(BuildContext context) {
    // Registrar el pago es irreversible -- bloquea el cierre del panel
    // (swipe, tap afuera, back) mientras _pagar() sigue en vuelo, para que
    // el usuario no pueda "cancelar" creyendo que no pasó nada cuando en
    // realidad el comprobante ya se procesó.
    return PopScope(
      canPop: !_enviando,
      child: AppBottomSheet(
        title: 'Pagar pedido',
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing15),
            AppTheme.scale(context, AppTheme.spacing6),
            AppTheme.scale(context, AppTheme.spacing15),
            AppTheme.scale(context, AppTheme.spacing18),
          ),
          child: _cargando
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(AppTheme.scale(context, 24)),
                    child: const CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pedidoDistintivo(
                        id: widget.pedido.solicitudId,
                        titulo: widget.pedido.solicitudTitulo,
                      ),
                      style: AppTheme.titleSmall,
                    ),
                    Text(
                      widget.pedido.nombreProveedor ?? 'El negocio',
                      style: AppTheme.bodySmall,
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppTheme.scale(context, AppTheme.spacing8),
                      runSpacing: AppTheme.scale(context, AppTheme.spacing6),
                      children: [
                        Text(
                          '\$${widget.pedido.montoTotal.toStringAsFixed(2)}',
                          style: AppTheme.titleSmall.copyWith(
                            color: AppTheme.primaryColor,
                          ),
                        ),
                        VerOfertaChip(ofertaId: widget.pedido.ofertaId),
                        VerDesgloseChip(ofertaId: widget.pedido.ofertaId),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),

                    if (_previa?.motivoAnulacion != null) ...[
                      _MotivoRechazoPrevio(
                        motivo: _previa!.motivoAnulacion!,
                        nota: _previa!.notaAnulacion,
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                    ],

                    if (_cuentas.isEmpty)
                      Text(
                        'El negocio no tiene una cuenta bancaria configurada '
                        'para recibir el pago. Contáctalo antes de continuar.',
                        style: AppTheme.bodySmall.copyWith(
                          color: AppTheme.errorColor,
                        ),
                      )
                    else ...[
                      Text('Cuenta de destino', style: AppTheme.labelSmall),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      DropdownButtonFormField<CuentaInfo>(
                        initialValue: _selectedCuenta,
                        isExpanded: true,
                        decoration: AppTheme.formInputDecoration(
                          'Cuenta',
                          LucideIcons.landmark,
                        ),
                        items: [
                          for (final cuenta in _cuentas)
                            DropdownMenuItem(
                              value: cuenta,
                              child: Text(
                                '${cuenta.numeroCuenta} · ${cuenta.tipoCuenta}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _selectedCuenta = v),
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      OutlinedButton.icon(
                        onPressed: _enviando ? null : _elegirComprobante,
                        icon: Icon(
                          _comprobante == null
                              ? LucideIcons.camera
                              : LucideIcons.check,
                        ),
                        label: Text(
                          _comprobante == null
                              ? 'Adjuntar comprobante'
                              : 'Comprobante adjunto',
                        ),
                      ),
                    ],

                    if (_error != null) ...[
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing6),
                      ),
                      Text(
                        _error!,
                        style: AppTheme.bodySmall.copyWith(
                          color: AppTheme.errorColor,
                        ),
                      ),
                    ],

                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing15),
                    ),
                    CustomButton(
                      text: 'Enviar comprobante',
                      onPressed: _cuentas.isEmpty ? null : _pagar,
                      isLoading: _enviando,
                      isDisabled: _cuentas.isEmpty,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Por qué rechazaron el comprobante anterior.
///
/// Va dentro de la hoja de pago y no solo en la notificación: si el cliente
/// la descartó, este es el único lugar donde puede enterarse de qué corregir.
class _MotivoRechazoPrevio extends StatelessWidget {
  final String motivo;
  final String? nota;

  const _MotivoRechazoPrevio({required this.motivo, this.nota});

  static const _instrucciones = {
    'ILEGIBLE': 'No se alcanzó a leer el comprobante. Vuelve a tomar la foto.',
    'MONTO_NO_COINCIDE': 'El monto transferido no coincidía con el del pedido.',
    'NO_ACREDITADO':
        'La transferencia no aparecía acreditada en la cuenta del negocio.',
    'REFERENCIA_DUPLICADA': 'Ese comprobante ya se había usado en otro pedido.',
    'OTRO': 'El negocio dejó un detalle:',
  };

  @override
  Widget build(BuildContext context) {
    final instruccion = _instrucciones[motivo] ?? _instrucciones['OTRO']!;

    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing9)),
      decoration: BoxDecoration(
        color: AppTheme.errorColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radius12),
        border: Border.all(color: AppTheme.errorColor.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.triangleAlert,
            size: AppTheme.scale(context, AppTheme.icon20),
            color: AppTheme.errorColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tu comprobante anterior fue rechazado',
                  style: AppTheme.labelSmall.copyWith(
                    color: AppTheme.errorColor,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  instruccion,
                  textAlign: TextAlign.justify,
                  style: AppTheme.bodySmall,
                ),
                if (nota != null && nota!.isNotEmpty)
                  Text(
                    nota!,
                    textAlign: TextAlign.justify,
                    style: AppTheme.bodyMedium,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
