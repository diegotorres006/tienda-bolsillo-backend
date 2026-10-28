import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/screens/calificacion_screen.dart';
import 'package:tienda_bolsillo/screens/crear_oferta_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/service/calificacion_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/estado_chip.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _Paso {
  ofertaEnviada,
  ofertaAceptada,
  pagoValidado,
  entregaCompletada,
  calificado,
}

class OrdenProveedorScreen extends StatefulWidget {
  final int ofertaId;
  final String? tituloSolicitud;

  const OrdenProveedorScreen({
    super.key,
    required this.ofertaId,
    this.tituloSolicitud,
  });

  @override
  State<OrdenProveedorScreen> createState() => _OrdenProveedorScreenState();
}

class _OrdenProveedorScreenState extends State<OrdenProveedorScreen> {
  final _ofertaService = OfertaService();
  final _transaccionService = TransaccionService();
  final _calificacionService = CalificacionService();

  OfertaResponse? _oferta;
  TransaccionResponse? _transaccion;
  bool _hasRated = false;
  bool _isLoading = true;
  String? _error;

  // Este resumen atraviesa 3 dominios (oferta aceptada, comprobante subido,
  // entrega/pago validado), cada uno con acciones que dispara el CLIENTE
  // mientras el proveedor puede estar viendo esta pantalla — sin escuchar
  // las 3 señales, el proveedor se quedaba viendo "Esperando..." aunque el
  // cliente ya hubiera avanzado, hasta un refresh manual.
  PedidosRefreshSignal? _pedidosSignal;
  PagosRefreshSignal? _pagosSignal;
  EntregasRefreshSignal? _entregasSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _load();
    _pedidosSignal = context.read<PedidosRefreshSignal>()
      ..addListener(_onRemoteEvent);
    _pagosSignal = context.read<PagosRefreshSignal>()
      ..addListener(_onRemoteEvent);
    _entregasSignal = context.read<EntregasRefreshSignal>()
      ..addListener(_onRemoteEvent);
  }

  void _onRemoteEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _load(silent: true);
    });
  }

  @override
  void dispose() {
    _pedidosSignal?.removeListener(_onRemoteEvent);
    _pagosSignal?.removeListener(_onRemoteEvent);
    _entregasSignal?.removeListener(_onRemoteEvent);
    _refreshDebounce?.cancel();
    _ofertaService.dispose();
    _transaccionService.dispose();
    _calificacionService.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    setState(() {
      _isLoading = _isLoading || !silent;
      if (!silent) _error = null;
    });
    try {
      final oferta = await _ofertaService.getOfferById(widget.ofertaId);
      if (!mounted) return;

      TransaccionResponse? transaccion;
      bool hasRated = false;

      if (oferta.estaAceptada) {
        try {
          transaccion = await _transaccionService.getTransaccionByOrden(
            oferta.id,
          );
          if (transaccion.entrega?.status == DeliveryStatus.completed) {
            hasRated = await _calificacionService.hasRatedTransaction(
              transaccion.id,
            );
          }
        } on TransaccionException catch (e) {
          if (e.statusCode != 404) rethrow;
          // 404 = no hay transacción aún, es un estado válido
        }
      }

      if (!mounted) return;
      setState(() {
        _oferta = oferta;
        _transaccion = transaccion;
        _hasRated = hasRated;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = 'No se pudo cargar el pedido. Intenta de nuevo.';
        _isLoading = false;
      });
    }
  }

  _Paso get _pasoActual {
    final oferta = _oferta;
    if (oferta == null) return _Paso.ofertaEnviada;
    if (!oferta.estaAceptada) return _Paso.ofertaAceptada;
    final tx = _transaccion;
    if (tx == null) return _Paso.pagoValidado;
    if (tx.estado != EstadoTransaccion.validada) return _Paso.pagoValidado;
    if (tx.entrega?.status != DeliveryStatus.completed) {
      return _Paso.entregaCompletada;
    }
    if (!_hasRated) return _Paso.calificado;
    return _Paso.calificado;
  }

  bool get _isAllDone =>
      _pasoActual == _Paso.calificado &&
      _transaccion?.entrega?.status == DeliveryStatus.completed &&
      _hasRated;

  _PasoEstado _estadoPaso(_Paso paso) {
    final actual = _pasoActual;
    final oferta = _oferta;
    if (oferta == null) return _PasoEstado.pendiente;

    switch (paso) {
      case _Paso.ofertaEnviada:
        return _PasoEstado.completado;

      case _Paso.ofertaAceptada:
        if (oferta.estaAceptada) return _PasoEstado.completado;
        return actual == _Paso.ofertaAceptada
            ? _PasoEstado.actual
            : _PasoEstado.pendiente;

      case _Paso.pagoValidado:
        final tx = _transaccion;
        if (tx != null && tx.estado == EstadoTransaccion.validada) {
          return _PasoEstado.completado;
        }
        return actual == _Paso.pagoValidado
            ? _PasoEstado.actual
            : _PasoEstado.pendiente;

      case _Paso.entregaCompletada:
        final tx = _transaccion;
        if (tx?.entrega?.status == DeliveryStatus.completed) {
          return _PasoEstado.completado;
        }
        return actual == _Paso.entregaCompletada
            ? _PasoEstado.actual
            : _PasoEstado.pendiente;

      case _Paso.calificado:
        if (_hasRated) return _PasoEstado.completado;
        return actual == _Paso.calificado
            ? _PasoEstado.actual
            : _PasoEstado.pendiente;
    }
  }

  Future<void> _accionPaso(_Paso paso) async {
    final oferta = _oferta;
    if (oferta == null) return;

    switch (paso) {
      case _Paso.ofertaEnviada:
      case _Paso.ofertaAceptada:
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(
            builder: (_) => CrearOfertaScreen(
              solicitudId: oferta.solicitudId,
              ofertaId: oferta.id,
            ),
          ),
        );
        _load();

      case _Paso.pagoValidado:
        final tx = _transaccion;
        if (tx != null) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => EntregaDetalleScreen(transaccionId: tx.id),
            ),
          );
          _load();
        }

      case _Paso.entregaCompletada:
        final tx = _transaccion;
        if (tx != null) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => EntregaDetalleScreen(transaccionId: tx.id),
            ),
          );
          _load();
        }

      case _Paso.calificado:
        final tx = _transaccion;
        if (tx != null) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CalificacionScreen(transaccionId: tx.id),
            ),
          );
          _load();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: Text(
          widget.tituloSolicitud ?? 'Resumen del pedido',
          style: AppTheme.titleMedium,
          overflow: TextOverflow.ellipsis,
        ),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
        backgroundColor: AppTheme.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppTheme.border),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : _error != null
          ? _buildError()
          : _buildContent(),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon48,
              color: AppTheme.primaryColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: AppTheme.bodyMedium.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
            ElevatedButton.icon(
              onPressed: _load,
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _buildHeaderCard()),
        SliverToBoxAdapter(child: _buildTimeline()),
        SliverToBoxAdapter(
          child: SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: _buildBottomAction(),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderCard() {
    final oferta = _oferta;
    final titulo = widget.tituloSolicitud ?? 'Pedido #${widget.ofertaId}';

    return Container(
      margin: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(AppTheme.radius12),
        boxShadow: [
          BoxShadow(
            color: AppTheme.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 16),
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          if (oferta != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            Row(
              children: [
                const Icon(
                  LucideIcons.circleDollarSign,
                  size: AppTheme.icon14,
                  color: AppTheme.textSecondary,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                Text(
                  'Monto: \$${oferta.montoMostrado.toStringAsFixed(2)}',
                  style: AppTheme.bodySmall,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing16)),
                const Icon(
                  LucideIcons.calendar,
                  size: AppTheme.icon14,
                  color: AppTheme.textSecondary,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                Text(_formatDate(oferta.createdAt), style: AppTheme.bodySmall),
              ],
            ),
          ],
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
          _buildEstadoBadge(),
        ],
      ),
    );
  }

  Widget _buildEstadoBadge() {
    if (_isAllDone) {
      return EstadoChip(
        label: 'Completado',
        color: AppTheme.secondaryColor,
        bordered: true,
      );
    }
    final oferta = _oferta;
    if (oferta == null) return const SizedBox.shrink();
    if (!oferta.estaAceptada) {
      return EstadoChip(
        label: 'En espera de aceptación',
        color: AppTheme.warningColor,
        bordered: true,
      );
    }
    final tx = _transaccion;
    if (tx == null) {
      return EstadoChip(
        label: 'Esperando pago',
        color: AppTheme.infoColor,
        bordered: true,
      );
    }
    if (tx.estado == EstadoTransaccion.anulada) {
      return EstadoChip(
        label: 'Esperando nuevo comprobante',
        color: AppTheme.warningColor,
        bordered: true,
      );
    }
    if (tx.estado != EstadoTransaccion.validada) {
      return EstadoChip(
        label: 'Pago pendiente de validación',
        color: AppTheme.warningColor,
        bordered: true,
      );
    }
    if (tx.entrega?.status != DeliveryStatus.completed) {
      return EstadoChip(
        label: 'En proceso de entrega',
        color: AppTheme.infoColor,
        bordered: true,
      );
    }
    return EstadoChip(
      label: 'Entrega completada',
      color: AppTheme.secondaryColor,
      bordered: true,
    );
  }

  Widget _buildTimeline() {
    final pagoDescripcion = _transaccion?.estado == EstadoTransaccion.anulada
        ? 'Rechazaste este comprobante. Esperando que el cliente suba uno nuevo.'
        : 'Revisa y valida el comprobante del cliente.';
    final pasos = [
      _PasoData(
        paso: _Paso.ofertaEnviada,
        titulo: 'Oferta enviada',
        descripcionActual: 'Tu oferta fue enviada al cliente.',
        descripcionPendiente: 'Pendiente',
        icon: LucideIcons.send,
      ),
      _PasoData(
        paso: _Paso.ofertaAceptada,
        titulo: 'Oferta aceptada',
        descripcionActual: 'El cliente aún no ha aceptado tu oferta.',
        descripcionPendiente: 'Esperando aceptación del cliente.',
        icon: LucideIcons.handshake,
      ),
      _PasoData(
        paso: _Paso.pagoValidado,
        titulo: 'Comprobante de pago',
        descripcionActual: pagoDescripcion,
        descripcionPendiente: 'El cliente aún no ha enviado el pago.',
        icon: LucideIcons.receiptText,
      ),
      _PasoData(
        paso: _Paso.entregaCompletada,
        titulo: 'Entrega',
        descripcionActual: 'Gestiona el estado de la entrega.',
        descripcionPendiente: 'Pendiente de entrega.',
        icon: LucideIcons.truck,
      ),
      _PasoData(
        paso: _Paso.calificado,
        titulo: 'Calificación',
        descripcionActual: 'Califica tu experiencia con el cliente.',
        descripcionPendiente: 'Pendiente de calificación.',
        icon: LucideIcons.star,
      ),
    ];

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
        vertical: AppTheme.scale(context, AppTheme.spacing12),
      ),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(AppTheme.radius12),
        boxShadow: [
          BoxShadow(
            color: AppTheme.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Progreso del pedido',
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 14),
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
              letterSpacing: 0.3,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
          ...List.generate(pasos.length, (i) {
            final data = pasos[i];
            final estado = _estadoPaso(data.paso);
            final isLast = i == pasos.length - 1;
            return _StepTile(
              data: data,
              estado: estado,
              isLast: isLast,
              onTap: estado == _PasoEstado.actual
                  ? () => _accionPaso(data.paso)
                  : null,
            );
          }),
        ],
      ),
    );
  }

  Widget _buildBottomAction() {
    if (_isLoading) return const SizedBox.shrink();

    if (_isAllDone) {
      return Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.checkCircle,
              color: AppTheme.secondaryColor,
              size: AppTheme.icon20,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
            Text(
              'Pedido completado',
              style: AppTheme.bodyMedium.copyWith(
                color: AppTheme.secondaryColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final paso = _pasoActual;
    final label = _labelBoton(paso);
    final available = _botonDisponible(paso);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing8),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing24),
      ),
      child: CustomButton(
        text: label,
        onPressed: available ? () => _accionPaso(paso) : null,
        height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
      ),
    );
  }

  String _labelBoton(_Paso paso) {
    switch (paso) {
      case _Paso.ofertaEnviada:
        return 'Ver oferta';
      case _Paso.ofertaAceptada:
        return 'Editar oferta';
      case _Paso.pagoValidado:
        return _transaccion == null
            ? 'Esperando pago del cliente'
            : 'Ver comprobante de pago';
      case _Paso.entregaCompletada:
        return 'Gestionar entrega';
      case _Paso.calificado:
        return 'Calificar experiencia';
    }
  }

  bool _botonDisponible(_Paso paso) {
    switch (paso) {
      case _Paso.ofertaEnviada:
      case _Paso.ofertaAceptada:
        return _oferta != null;
      case _Paso.pagoValidado:
        return _transaccion != null;
      case _Paso.entregaCompletada:
        return _transaccion != null;
      case _Paso.calificado:
        return _transaccion != null;
    }
  }

  String _formatDate(DateTime dt) {
    const months = [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }
}

enum _PasoEstado { completado, actual, pendiente }

class _PasoData {
  final _Paso paso;
  final String titulo;
  final String descripcionActual;
  final String descripcionPendiente;
  final IconData icon;

  const _PasoData({
    required this.paso,
    required this.titulo,
    required this.descripcionActual,
    required this.descripcionPendiente,
    required this.icon,
  });
}

class _StepTile extends StatelessWidget {
  final _PasoData data;
  final _PasoEstado estado;
  final bool isLast;
  final VoidCallback? onTap;

  const _StepTile({
    required this.data,
    required this.estado,
    required this.isLast,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (circleColor, iconColor, titleColor) = switch (estado) {
      _PasoEstado.completado => (
        AppTheme.secondaryColor,
        AppTheme.white,
        AppTheme.textPrimary,
      ),
      _PasoEstado.actual => (
        AppTheme.primaryColor,
        AppTheme.white,
        AppTheme.textPrimary,
      ),
      _PasoEstado.pendiente => (
        AppTheme.surfaceSubtle,
        AppTheme.textTertiary,
        AppTheme.textTertiary,
      ),
    };

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Columna izquierda: círculo + línea
          SizedBox(
            width: AppTheme.scale(context, 44),
            child: Column(
              children: [
                Container(
                  width: AppTheme.scale(context, 36),
                  height: AppTheme.scale(context, 36),
                  decoration: BoxDecoration(
                    color: circleColor,
                    shape: BoxShape.circle,
                    border: estado == _PasoEstado.pendiente
                        ? Border.all(color: AppTheme.border)
                        : null,
                  ),
                  child: estado == _PasoEstado.completado
                      ? const Icon(
                          LucideIcons.check,
                          color: AppTheme.white,
                          size: AppTheme.icon18,
                        )
                      : Icon(
                          data.icon,
                          color: iconColor,
                          size: AppTheme.icon18,
                        ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: EdgeInsets.symmetric(
                        vertical: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      color: estado == _PasoEstado.completado
                          ? AppTheme.secondaryColor
                          : AppTheme.border,
                    ),
                  ),
              ],
            ),
          ),

          SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),

          // Columna derecha: texto y acción
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: isLast
                    ? 0
                    : AppTheme.scale(context, AppTheme.spacing20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                  Text(
                    data.titulo,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 14),
                      fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                  Text(
                    estado == _PasoEstado.pendiente
                        ? data.descripcionPendiente
                        : data.descripcionActual,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      color: estado == _PasoEstado.pendiente
                          ? AppTheme.textTertiary
                          : AppTheme.textSecondary,
                    ),
                  ),
                  if (onTap != null) ...[
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing8),
                    ),
                    GestureDetector(
                      onTap: onTap,
                      child: Text(
                        'Ir ahora →',
                        style: TextStyle(
                          fontSize: AppTheme.scaleText(context, 12),
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryColor,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
