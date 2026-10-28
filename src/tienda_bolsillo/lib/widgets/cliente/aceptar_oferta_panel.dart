import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/transaccion_controller.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/cuenta_service.dart';
import 'package:tienda_bolsillo/service/nav_badge_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/utils/cliente_nivel_gate.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

Future<void> showAceptarOfertaPanel(
  BuildContext context, {
  required OfertaOrdenada oferta,
  required int solicitudId,
  required VoidCallback onSuccess,
}) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _AceptarPanel(
      oferta: oferta,
      solicitudId: solicitudId,
      onSuccess: onSuccess,
    ),
  );
}

class _AceptarPanel extends StatefulWidget {
  final OfertaOrdenada oferta;
  final int solicitudId;
  final VoidCallback onSuccess;

  const _AceptarPanel({
    required this.oferta,
    required this.solicitudId,
    required this.onSuccess,
  });

  @override
  State<_AceptarPanel> createState() => _AceptarPanelState();
}

class _AceptarPanelState extends State<_AceptarPanel> {
  final _cuentaService = CuentaService();
  final _solicitudService = SolicitudService();
  final _controller = TransaccionController();

  // Selección de modalidad
  TipoEntregaOfertaEnum? _tipoEntrega;

  double get _montoTotal {
    // Base sin recargo: `montoMostrado` ya puede venir con el recargo de
    // envío incluido (cuando domicilio es la única modalidad, el backend lo
    // reporta como totalMinimo = subtotal + recargo), así que sumarlo de
    // nuevo aquí lo duplicaba.
    final base = widget.oferta.subtotalProductos;
    if (_tipoEntrega == TipoEntregaOfertaEnum.retiroTienda) {
      return base + (widget.oferta.logistica.retiroTienda?.recargo ?? 0);
    }
    if (_tipoEntrega == TipoEntregaOfertaEnum.envioDomicilio) {
      return base + (widget.oferta.logistica.envioDomicilio?.recargo ?? 0);
    }
    return base;
  }

  /// Recargo de envío de la modalidad actualmente elegida, para mostrarlo
  /// junto al total y que quede claro que ese extra es por la entrega a
  /// domicilio -- antes solo se veía dentro de la tarjeta del selector,
  /// lejos del total de arriba.
  double get _recargoEnvioActual {
    if (_tipoEntrega != TipoEntregaOfertaEnum.envioDomicilio) return 0;
    return widget.oferta.logistica.envioDomicilio?.recargo ?? 0;
  }

  // Cuentas bancarias
  List<CuentaInfo> _cuentas = [];
  bool _loadingCuentas = true;
  String? _cuentasError;
  CuentaInfo? _selectedCuenta;

  // Comprobante
  File? _comprobante;

  // Estado del envío
  bool _submitting = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    // Pre-seleccionar modalidad si solo hay una
    final modalidades = widget.oferta.logistica.modalidadesDisponibles;
    if (modalidades.length == 1) _tipoEntrega = modalidades.first;

    _controller.setProveedorId(widget.oferta.proveedorId);
    _controller.setMonto(_montoTotal);
    _controller.setFechaPago(DateTime.now().toIso8601String());
    if (widget.oferta.soloPagoLocal) {
      _loadingCuentas = false;
    } else {
      _loadCuentas();
    }
  }

  @override
  void dispose() {
    _cuentaService.dispose();
    _solicitudService.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadCuentas() async {
    setState(() {
      _loadingCuentas = true;
      _cuentasError = null;
    });
    try {
      final cuentas = await _cuentaService.getCuentasByProveedor(
        widget.oferta.proveedorId,
      );
      if (!mounted) return;
      setState(() {
        _cuentas = cuentas;
        _loadingCuentas = false;
        if (cuentas.length == 1) {
          _selectedCuenta = cuentas.first;
          _controller.setCuentaDestinoId(cuentas.first.id);
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cuentasError = 'No se pudieron cargar las cuentas bancarias';
        _loadingCuentas = false;
      });
    }
  }

  Future<void> _pickComprobante() async {
    final source = await showImageSourceSheet(context);
    if (source == null || !mounted) return;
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
        _submitError = ok
            ? null
            : 'No se pudo procesar la imagen. Intenta seleccionarla de nuevo.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _comprobante = null;
        _submitError =
            'No se pudo procesar la imagen. Intenta seleccionarla de nuevo.';
      });
    }
  }

  /// Con confirmación manual el pago no puede ocurrir al aceptar: el pedido
  /// queda esperando al negocio. Pedir el comprobante ahora sería hacerle
  /// subir una foto que el backend va a rechazar.
  bool get _esperaConfirmacion =>
      widget.oferta.proveedor?.confirmaManualmente ?? false;

  Future<void> _confirmar() async {
    if (!await ensureClienteNivelAprobado(context)) return;
    if (!mounted) return;

    final requierePago = !widget.oferta.soloPagoLocal && !_esperaConfirmacion;

    if (_tipoEntrega == null) {
      setState(() => _submitError = 'Selecciona la modalidad de entrega.');
      return;
    }
    if (requierePago && _cuentas.isEmpty) {
      setState(
        () => _submitError =
            'El negocio no tiene una cuenta bancaria configurada para recibir el pago. Contáctalo antes de continuar.',
      );
      return;
    }
    if (requierePago && _selectedCuenta == null) {
      setState(
        () => _submitError = 'Selecciona una cuenta bancaria de destino.',
      );
      return;
    }
    if (requierePago && _comprobante == null) {
      setState(() => _submitError = 'Adjunta la foto del comprobante de pago.');
      return;
    }
    // Salvaguarda: `_comprobante` (File) y `comprobanteBase64` (controller)
    // deberían ir siempre sincronizados vía `setComprobanteImage`, pero
    // verificarlo acá evita aceptar la oferta (paso irreversible) si por
    // algún motivo quedaron desincronizados.
    if (requierePago && _controller.comprobanteBase64 == null) {
      setState(
        () => _submitError =
            'No se pudo procesar el comprobante. Vuelve a seleccionarlo.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      // 1. Aceptar la oferta
      final aceptada = await _solicitudService.acceptRequestOffer(
        widget.solicitudId,
        widget.oferta.id,
        _tipoEntrega!,
      );

      if (!mounted) return;

      // La oferta ya quedó aceptada (en las 3 ramas de éxito de abajo), así
      // que deja de estar "pendiente de revisión" para el badge de la tab
      // "Paga" — limpiarlo acá en vez de esperar a la próxima
      // reconciliación (hasta 2 min, o al volver a foreground).
      context.read<NavBadgeSignal>().clearOferta(
        widget.solicitudId,
        widget.oferta.id,
      );
      // La oferta ya cambió de estado en el backend sin importar lo que
      // pase después con el pago -- sin esto, "Pide"/el detalle de la
      // solicitud (y el "Mis ofertas" del proveedor) quedan mostrando la
      // oferta como si siguiera pendiente hasta el próximo poll.
      context.read<OfertasRefreshSignal>().notify();

      if (_esperaConfirmacion) {
        // El pedido queda reservado esperando al negocio. El pago se
        // completa después desde "Paga", cuando llegue su confirmación.
        Navigator.pop(context);
        await AppDialog.success(
          context,
          title: 'Oferta aceptada',
          message:
              'El negocio debe confirmar tu pedido antes de que puedas '
              'pagarlo. Te avisamos apenas lo haga.',
        );
        widget.onSuccess();
        return;
      }

      if (!requierePago) {
        // Registrar igual la transacción (sin comprobante, pago en el
        // local): el backend la verifica de inmediato y el pedido pasa
        // directo a Entregas del proveedor, sin pasar por Cobros.
        _controller.setOrdenId(aceptada.id);
        final okLocal = await _controller.createTransaccionPagoLocal();
        if (!mounted) return;

        // La Entrega se crea en el mismo request de arriba — sin este
        // notify, la propia tab "Recibe" del cliente (badge + lista) no se
        // actualiza hasta el poll de 2 min o el resume (mismo motivo por el
        // que pagos_proveedor_screen.dart lo hace tras validar un comprobante).
        if (okLocal) context.read<EntregasRefreshSignal>().notify();

        Navigator.pop(context);
        if (okLocal) {
          await AppDialog.success(
            context,
            title: 'Listo',
            message:
                'Oferta aceptada. Paga directamente en el local al retirar tu pedido.',
          );
        } else {
          // La oferta fue aceptada pero no se pudo registrar la reserva de
          // pago en el local — no ocultar la falla como si todo hubiera
          // salido bien.
          if (mounted) {
            AppDialog.blocked(
              context,
              title: 'Oferta aceptada',
              message:
                  'La oferta fue aceptada, pero no se pudo registrar el pago en el local. Puedes hacerlo más tarde desde tus transacciones.',
            );
          }
        }
        widget.onSuccess();
        return;
      }

      // 2. Registrar el pago
      _controller.setOrdenId(aceptada.id);
      if (_selectedCuenta != null) {
        _controller.setCuentaDestinoId(_selectedCuenta!.id);
      }

      final ok = await _controller.createTransaccion();
      if (!mounted) return;

      if (ok) {
        Navigator.pop(context);
        await AppDialog.success(
          context,
          title: 'Listo',
          message:
              'Oferta aceptada y comprobante enviado. El negocio recibirá una notificación.',
        );
        widget.onSuccess();
      } else {
        // La oferta fue aceptada pero el pago falló — notificar sin bloquear
        Navigator.pop(context);
        if (mounted) {
          AppDialog.blocked(
            context,
            title: 'Oferta aceptada',
            message:
                // El motivo real del backend, no un texto genérico: "el
                // negocio no confirmó" y "el monto no coincide" piden cosas
                // distintas del cliente.
                _controller.errorMessage ??
                'No se pudo registrar el comprobante. Puedes pagarlo desde la pestaña Paga.',
          );
          widget.onSuccess();
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = 'No se pudo procesar la solicitud. Intenta de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final providerName =
        widget.oferta.proveedor?.nombreComercial ??
        widget.oferta.proveedor?.razonSocial ??
        'Negocio';
    final bottomPadding =
        MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;
    final modalidades = widget.oferta.logistica.modalidadesDisponibles;

    // Aceptar una oferta (y el pago que puede ir con ella) es irreversible
    // -- bloquea el cierre del panel (swipe, tap afuera, back) mientras
    // _confirmar() sigue en vuelo, para que el usuario no pueda "cancelar"
    // creyendo que no pasó nada cuando en realidad ya se procesó.
    return PopScope(
      canPop: !_submitting,
      child: Container(
        margin: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing12),
          0,
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing12),
        ),
        decoration: BoxDecoration(
          color: AppTheme.white,
          borderRadius: BorderRadius.circular(AppTheme.radius18),
          boxShadow: AppTheme.shadowLarge,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              const SheetDragHandle(),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing15),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.checkCircle,
                          color: AppTheme.primaryColor,
                          size: AppTheme.icon24,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing6),
                        ),
                        Expanded(
                          child: Text(
                            'Aceptar oferta',
                            style: AppTheme.labelSmall.copyWith(
                              fontFamily: AppTheme.fontFamily,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '\$${_montoTotal.toStringAsFixed(2)}',
                              style: AppTheme.titleSmall.copyWith(
                                fontFamily: AppTheme.fontFamily,
                                color: AppTheme.primaryColor,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (_recargoEnvioActual > 0)
                              Text(
                                '+\$${_recargoEnvioActual.toStringAsFixed(2)} envío',
                                style: AppTheme.caption.copyWith(
                                  fontFamily: AppTheme.fontFamily,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing3),
                    ),
                    Text(
                      providerName,
                      style: AppTheme.caption.copyWith(
                        fontFamily: AppTheme.fontFamily,
                        color: AppTheme.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              Divider(height: 1, color: AppTheme.surfaceSubtle),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

              if (modalidades.isNotEmpty) ...[
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing15),
                  ),
                  child: Text(
                    'MODALIDAD DE ENTREGA',
                    style: AppTheme.overline.copyWith(
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: Column(
                    children: modalidades
                        .map(
                          (m) => _EntregaOpcionRow(
                            tipo: m,
                            logistica: widget.oferta.logistica,
                            precioBase: widget.oferta.subtotalProductos,
                            isSelected: _tipoEntrega == m,
                            onTap: () {
                              setState(() => _tipoEntrega = m);
                              _controller.setMonto(_montoTotal);
                            },
                          ),
                        )
                        .toList(),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Divider(height: 1, color: AppTheme.surfaceSubtle),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              ],

              // Sección: datos bancarios y comprobante (no aplica si la
              // oferta solo acepta pago en el local).
              if (!widget.oferta.soloPagoLocal) ...[
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: _buildBancosSection(),
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Divider(height: 1, color: AppTheme.surfaceSubtle),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing15),
                  ),
                  child: Text(
                    'COMPROBANTE DE PAGO',
                    style: AppTheme.overline.copyWith(
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: _buildComprobanteSection(),
                ),
              ] else
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: Text(
                    'Pagarás directamente en el local al retirar tu pedido.',
                    style: AppTheme.caption.copyWith(
                      fontFamily: AppTheme.fontFamily,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),

              if (_submitError != null) ...[
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: Text(
                    _submitError!,
                    style: AppTheme.caption.copyWith(
                      fontFamily: AppTheme.fontFamily,
                      color: AppTheme.errorColor,
                    ),
                  ),
                ),
              ],

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing12),
                  0,
                  AppTheme.scale(context, AppTheme.spacing12),
                  AppTheme.scale(context, AppTheme.spacing12),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submitting ? null : _confirmar,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      disabledBackgroundColor: AppTheme.border,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AppTheme.borderRadiusLarge,
                        ),
                      ),
                      padding: EdgeInsets.symmetric(
                        vertical: AppTheme.scale(context, AppTheme.spacing14),
                      ),
                    ),
                    child: _submitting
                        ? SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing18),
                            width: AppTheme.scale(context, AppTheme.spacing18),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.white,
                            ),
                          )
                        : Text(
                            'Confirmar',
                            style: AppTheme.bodyMedium.copyWith(
                              fontFamily: AppTheme.fontFamily,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.white,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBancosSection() {
    if (_loadingCuentas) {
      return Padding(
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing12),
        ),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_cuentasError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _cuentasError!,
            style: AppTheme.caption.copyWith(
              fontFamily: AppTheme.fontFamily,
              color: AppTheme.errorColor,
            ),
          ),
          TextButton.icon(
            onPressed: _loadCuentas,
            icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon16),
            label: Text(
              'Reintentar',
              style: AppTheme.caption.copyWith(fontFamily: AppTheme.fontFamily),
            ),
          ),
        ],
      );
    }
    if (_cuentas.isEmpty) {
      return Container(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing9)),
        decoration: BoxDecoration(
          color: AppTheme.errorColor.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          border: Border.all(
            color: AppTheme.errorColor.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              LucideIcons.triangleAlert,
              size: AppTheme.icon16,
              color: AppTheme.errorColor,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
            Expanded(
              child: Text(
                'El negocio no tiene cuentas bancarias. Contáctalo por el chat.',
                textAlign: TextAlign.justify,
                style: AppTheme.caption.copyWith(
                  fontFamily: AppTheme.fontFamily,
                  color: AppTheme.errorColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Si hay más de una cuenta, mostrar selector
    if (_cuentas.length > 1) {
      return Column(
        children: [
          DropdownButtonFormField<CuentaInfo>(
            initialValue: _selectedCuenta,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Cuenta de destino',
              prefixIcon: const Icon(
                LucideIcons.landmark,
                size: AppTheme.icon20,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius10),
                borderSide: const BorderSide(color: AppTheme.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius10),
                borderSide: const BorderSide(color: AppTheme.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius10),
                borderSide: const BorderSide(
                  color: AppTheme.primaryColor,
                  width: 1.5,
                ),
              ),
              filled: true,
              fillColor: AppTheme.white,
            ),
            hint: Text(
              'Selecciona una cuenta',
              style: AppTheme.caption.copyWith(fontFamily: AppTheme.fontFamily),
            ),
            items: _cuentas.map((c) {
              return DropdownMenuItem<CuentaInfo>(
                value: c,
                child: Text(
                  '${c.banco?.nombreBanco ?? 'Banco'} · ${c.tipoCuentaLabel}',
                  style: AppTheme.caption.copyWith(
                    fontFamily: AppTheme.fontFamily,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: (c) {
              setState(() => _selectedCuenta = c);
              if (c != null) _controller.setCuentaDestinoId(c.id);
            },
          ),
          if (_selectedCuenta != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
            _CuentaDetallesCard(cuenta: _selectedCuenta!),
          ],
        ],
      );
    }

    // Una sola cuenta: mostrar directo
    return _CuentaDetallesCard(cuenta: _cuentas.first);
  }

  Widget _buildComprobanteSection() {
    if (_comprobante != null) {
      return Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => AppImageViewer.showFile(context, _comprobante!),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.radius10),
              child: Image.file(
                _comprobante!,
                width: AppTheme.scale(context, 64),
                height: AppTheme.scale(context, 64),
                fit: BoxFit.cover,
              ),
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Comprobante adjunto',
                  style: AppTheme.caption.copyWith(
                    fontFamily: AppTheme.fontFamily,
                    color: AppTheme.successColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextButton.icon(
                  onPressed: _pickComprobante,
                  icon: const Icon(LucideIcons.pencil, size: AppTheme.icon16),
                  label: Text(
                    'Cambiar',
                    style: AppTheme.caption.copyWith(
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: _pickComprobante,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing12),
          horizontal: AppTheme.scale(context, AppTheme.spacing9),
        ),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          border: Border.all(color: AppTheme.border, style: BorderStyle.solid),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.imagePlus,
              color: AppTheme.primaryColor,
              size: AppTheme.icon24,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              'Adjuntar comprobante',
              style: AppTheme.bodyMedium.copyWith(
                fontFamily: AppTheme.fontFamily,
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

// ── Fila de modalidad de entrega ──────────────────────────────────────────────

class _EntregaOpcionRow extends StatelessWidget {
  final TipoEntregaOfertaEnum tipo;
  final OfertaLogistica logistica;
  final double precioBase;
  final bool isSelected;
  final VoidCallback onTap;

  const _EntregaOpcionRow({
    required this.tipo,
    required this.logistica,
    required this.precioBase,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isRetiro = tipo == TipoEntregaOfertaEnum.retiroTienda;
    final modalInfo = isRetiro
        ? logistica.retiroTienda
        : logistica.envioDomicilio;
    final recargo = modalInfo?.recargo ?? 0;
    final total = precioBase + recargo;
    final icon = isRetiro ? LucideIcons.store : LucideIcons.truck;
    final label = isRetiro ? 'Retiro en el local' : 'Envío a domicilio';
    final recargoLabel = recargo == 0
        ? 'Sin recargo'
        : '+\$${recargo.toStringAsFixed(2)}';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.only(
          bottom: AppTheme.scale(context, AppTheme.spacing6),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing9),
          vertical: AppTheme.scale(context, AppTheme.spacing9),
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primaryColor.withValues(alpha: 0.06)
              : AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          border: Border.all(
            color: isSelected ? AppTheme.primaryColor : AppTheme.border,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: AppTheme.icon36,
              height: AppTheme.icon36,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppTheme.primaryColor.withValues(alpha: 0.10)
                    : AppTheme.border.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(AppTheme.radius6),
              ),
              child: Icon(
                icon,
                size: AppTheme.icon20,
                color: isSelected
                    ? AppTheme.primaryColor
                    : AppTheme.textSecondary,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AppTheme.caption.copyWith(
                      fontFamily: AppTheme.fontFamily,
                      color: isSelected
                          ? AppTheme.primaryColor
                          : AppTheme.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // Solo "Sin recargo": el monto del recargo (>0) ya se ve
                  // junto al total de arriba cuando esta es la modalidad
                  // elegida -- repetirlo acá era redundante.
                  if (recargo == 0)
                    Text(
                      recargoLabel,
                      style: AppTheme.captionStrong.copyWith(
                        fontFamily: AppTheme.fontFamily,
                        color: AppTheme.successColor,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              '\$${total.toStringAsFixed(2)}',
              style: AppTheme.labelSmall.copyWith(
                fontFamily: AppTheme.fontFamily,
                color: isSelected
                    ? AppTheme.primaryColor
                    : AppTheme.textPrimary,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
            Icon(
              isSelected ? LucideIcons.circleDot : LucideIcons.circle,
              size: AppTheme.icon20,
              color: isSelected ? AppTheme.primaryColor : AppTheme.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Tarjeta de detalles bancarios (copiables) ─────────────────────────────────

class _CuentaDetallesCard extends StatelessWidget {
  final CuentaInfo cuenta;

  const _CuentaDetallesCard({required this.cuenta});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing9)),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        border: Border.all(
          color: AppTheme.primaryColor.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.info,
                size: AppTheme.icon14,
                color: AppTheme.primaryColor,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing5)),
              Text(
                'Datos para la transferencia',
                style: AppTheme.captionStrong.copyWith(
                  fontFamily: AppTheme.fontFamily,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryColor,
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          _DetalleRow(label: 'Banco', value: cuenta.banco?.nombreBanco ?? '—'),
          _DetalleRow(label: 'Tipo', value: cuenta.tipoCuentaLabel),
          _DetalleRowCopiable(
            label: 'Número de cuenta',
            value: cuenta.numeroCuenta,
            highlight: true,
          ),
          _DetalleRow(
            label: 'Titular',
            value: cuenta.nombreTitular,
            highlight: true,
          ),
          _DetalleRowCopiable(label: 'Cédula', value: cuenta.ciRuc),
        ],
      ),
    );
  }
}

class _DetalleRow extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _DetalleRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTheme.overline.copyWith(fontFamily: AppTheme.fontFamily),
          ),
          Text(
            value,
            style: (highlight ? AppTheme.titleSmall : AppTheme.labelSmall)
                .copyWith(fontFamily: AppTheme.fontFamily),
          ),
        ],
      ),
    );
  }
}

class _DetalleRowCopiable extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _DetalleRowCopiable({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTheme.overline.copyWith(fontFamily: AppTheme.fontFamily),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  style: (highlight ? AppTheme.titleSmall : AppTheme.labelSmall)
                      .copyWith(fontFamily: AppTheme.fontFamily),
                ),
              ),
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: value));
                  AppTheme.showSuccessToast(
                    context,
                    '$label copiado',
                    duration: const Duration(seconds: 1),
                  );
                },
                child: Padding(
                  padding: EdgeInsets.only(
                    left: AppTheme.scale(context, AppTheme.spacing6),
                  ),
                  child: Icon(
                    LucideIcons.copy,
                    size: AppTheme.icon14,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
