import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/provider/motivo_anulacion_sheet.dart';
import 'package:tienda_bolsillo/models/entrega_detalle_seed.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/photo_card_badge.dart';
import 'package:tienda_bolsillo/widgets/responsive_photo_stack.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class PagosProveedorScreen extends StatefulWidget {
  final bool isEmbedded;
  final EstadoTransaccion estadoFiltro;

  const PagosProveedorScreen({
    super.key,
    this.isEmbedded = false,
    this.estadoFiltro = EstadoTransaccion.pendiente,
  });

  @override
  State<PagosProveedorScreen> createState() => _PagosProveedorScreenState();
}

class _PagosProveedorScreenState extends State<PagosProveedorScreen> {
  final _transaccionService = TransaccionService();
  final _clienteService = ClienteService();
  final _ofertaService = OfertaService();
  final _solicitudService = SolicitudService();
  final _scrollController = ScrollController();

  final List<TransaccionResponse> _items = [];

  // Enriquecimiento progresivo en background
  final Map<int, String> _clienteNombres = {};
  final Map<int, String> _distintivosOrdenes = {};
  final Map<int, Uint8List> _comprobanteBytes = {};
  final Map<int, Uint8List> _ofertaBytes = {};
  final Set<int> _imageResolved = {};
  final Set<int> _comprobanteLoadFailed = {};
  final Set<int> _processingIds = {};

  int _page = 1;
  int _totalPages = 1;
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  String? _errorMessage;

  // Refresco automático ante eventos FCM de pago (ver PagosRefreshSignal).
  PagosRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadFirst();
    _refreshSignal = context.read<PagosRefreshSignal>();
    _refreshSignal!.addListener(_onPagoEvent);
  }

  /// Coalesce ráfagas de eventos FCM cercanos en un solo refresh.
  void _onPagoEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted) _loadFirst();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _transaccionService.dispose();
    _clienteService.dispose();
    _ofertaService.dispose();
    _solicitudService.dispose();
    _refreshSignal?.removeListener(_onPagoEvent);
    _refreshDebounce?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) _loadMore();
  }

  Future<void> _loadFirst() async {
    if (_isLoading || _isRefreshing) return;
    final isFirstLoad = _items.isEmpty;
    setState(() {
      _errorMessage = null;
      _page = 1;

      if (isFirstLoad) {
        _isLoading = true;
      } else {
        _isRefreshing = true;
      }
    });

    try {
      final result = await _transaccionService.getTransaccionesByProveedor(
        page: 1,
        limit: 10,
        estado: widget.estadoFiltro,
      );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(result.items);
        _totalPages = result.totalPages;
        _isLoading = false;
        _isRefreshing = false;
      });
      _enrichAsync(result.items);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
        _errorMessage = AppErrorMessages.fromException(e);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || _isLoading || _isRefreshing || _page >= _totalPages) {
      return;
    }
    setState(() => _isLoadingMore = true);
    try {
      final nextPage = _page + 1;
      final result = await _transaccionService.getTransaccionesByProveedor(
        page: nextPage,
        limit: 10,
        estado: widget.estadoFiltro,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(result.items);
        _page = nextPage;
        _totalPages = result.totalPages;
        _isLoadingMore = false;
      });
      _enrichAsync(result.items);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  void _enrichAsync(List<TransaccionResponse> txs) async {
    for (final tx in txs) {
      if (!_clienteNombres.containsKey(tx.clienteId)) {
        try {
          final cliente = await _clienteService.getCustomerById(tx.clienteId);
          if (!mounted) return;
          setState(
            () => _clienteNombres[tx.clienteId] = cliente.nombreCompleto,
          );
        } catch (_) {
          if (mounted) {
            setState(
              () => _clienteNombres[tx.clienteId] = 'Cliente #${tx.clienteId}',
            );
          }
        }
      }
      if (tx.ordenId != null && !_distintivosOrdenes.containsKey(tx.ordenId)) {
        try {
          final oferta = await _ofertaService.getOfferById(tx.ordenId!);
          final solicitud = await _solicitudService.getRequestById(
            oferta.solicitudId,
          );
          if (!mounted) return;
          setState(
            () => _distintivosOrdenes[tx.ordenId!] = pedidoDistintivo(
              id: solicitud.id,
              titulo: solicitud.titulo,
            ),
          );
        } catch (_) {
          if (mounted) {
            setState(() => _distintivosOrdenes[tx.ordenId!] = 'Pago #${tx.id}');
          }
        }
      }

      if (!_imageResolved.contains(tx.id)) {
        await _loadPagoImage(tx);
      }
    }
  }

  Future<void> _loadPagoImage(TransaccionResponse tx) async {
    Uint8List? comprobante;
    var comprobanteLoadFailed = false;

    // Si el pago fue en el local nunca existió un comprobante que
    // descargar: no tiene sentido pedirlo al backend.
    if (!tx.esPagoLocal) {
      try {
        comprobante = await _transaccionService.getTransaccionImagenBytes(
          tx.id,
        );
      } catch (_) {
        comprobante = null;
        comprobanteLoadFailed = true;
      }
    }

    Uint8List? ofertaImg;
    if (comprobante == null && tx.ordenId != null) {
      try {
        final oferta = await _ofertaService.getOfferById(tx.ordenId!);
        if (oferta.imagenId != null) {
          ofertaImg = await _ofertaService.getOfferImageBytes(oferta.imagenId!);
        }
      } catch (_) {
        ofertaImg = null;
      }
    }

    if (!mounted) return;
    setState(() {
      if (comprobante != null) _comprobanteBytes[tx.id] = comprobante;
      if (ofertaImg != null) _ofertaBytes[tx.id] = ofertaImg;
      if (comprobanteLoadFailed) _comprobanteLoadFailed.add(tx.id);
      _imageResolved.add(tx.id);
    });
  }

  Future<void> _handleAceptar(TransaccionResponse tx) async {
    // Pago en el local: no hay comprobante que validar, es más una reserva
    // — el diálogo habla de retiro y pago en el local, no de "validar".
    final esLocal = tx.esPagoLocal;
    final pedido = _distintivosOrdenes[tx.ordenId] ?? 'Pago #${tx.id}';
    final confirmed = await AppDialog.confirm(
      context,
      title: esLocal ? '¿Confirmar este retiro?' : '¿Validar este comprobante?',
      message: esLocal
          ? '$pedido — el cliente pagará al retirar. '
                'No podrás deshacerlo después.'
          : '$pedido — no podrás deshacerlo después.',
      confirmLabel: esLocal ? 'Confirmar' : 'Aceptar',
      cancelLabel: 'Todavía no',
      confirmColor: AppTheme.successColor,
      icon: esLocal ? LucideIcons.store : LucideIcons.checkCircle,
    );
    if (confirmed != true) return;
    final success = await _runTransaccionAction(
      tx,
      action: () => _transaccionService.validarTransaccion(tx.id),
      // Validar crea la Entrega en ese mismo instante — sin esto el badge
      // "Entrega" del bottom nav no subía hasta el poll de 2 min.
      notifyEntregas: true,
    );
    // Tras validar, se lo lleva directo a gestionar la entrega de ese
    // pedido — es el siguiente paso natural, ya no tiene que buscarlo.
    if (success && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EntregaDetalleScreen(
            transaccionId: tx.id,
            seed: EntregaDetalleSeed(
              transaccionId: tx.id,
              titulo: _distintivosOrdenes[tx.ordenId] ?? 'Pago #${tx.id}',
              counterpartName:
                  _clienteNombres[tx.clienteId] ?? 'Cliente #${tx.clienteId}',
            ),
          ),
        ),
      );
      if (mounted) _loadFirst();
    }
  }

  Future<void> _handleAnular(TransaccionResponse tx) async {
    final esLocal = tx.esPagoLocal;
    final pedido = _distintivosOrdenes[tx.ordenId] ?? 'Pago #${tx.id}';
    final result = await AppDialog.threeActions(
      context,
      title: esLocal ? '¿Cancelar esta reserva?' : '¿Anular este pago?',
      message: esLocal
          ? '$pedido — es irreversible. Si algo cambió, prueba primero '
                'hablar con el cliente.'
          : '$pedido — es irreversible. Si el comprobante no cuadra, '
                'prueba primero hablar con el cliente para que suba uno '
                'nuevo.',
      primaryLabel: esLocal ? 'Cancelar reserva' : 'Anular pago',
      primaryColor: AppTheme.errorColor,
      secondaryLabel: 'Hablar con el cliente',
    );

    if (result == ThreeWayDialogResult.secondary) {
      await _handleComunicacion(tx);
      return;
    }
    if (result != ThreeWayDialogResult.primary || !mounted) return;

    // Un pago en el local no tiene comprobante que rechazar: ahí la
    // cancelación es de la reserva, no del comprobante.
    MotivoAnulacionResult? motivo;
    if (!esLocal) {
      motivo = await showMotivoAnulacionSheet(context);
      if (motivo == null || !mounted) return;
    }

    await _runTransaccionAction(
      tx,
      action: () => _transaccionService.anularTransaccion(
        tx.id,
        motivo: (motivo?.motivo ?? MotivoAnulacion.otro).value,
        nota:
            motivo?.nota ?? (esLocal ? 'El negocio canceló la reserva.' : null),
      ),
    );
  }

  Future<bool> _runTransaccionAction(
    TransaccionResponse tx, {
    required Future<TransaccionResponse> Function() action,
    bool notifyEntregas = false,
  }) async {
    setState(() => _processingIds.add(tx.id));
    try {
      final updated = await action();
      if (!mounted) return false;
      setState(() {
        // El pago ya no pertenece a esta vista -- se retira de la lista en
        // vez de solo actualizar su badge de estado.
        if (updated.estado != widget.estadoFiltro) {
          _items.removeWhere((e) => e.id == tx.id);
        } else {
          final idx = _items.indexWhere((e) => e.id == tx.id);
          if (idx != -1) _items[idx] = updated;
        }
      });
      context.read<PagosRefreshSignal>().notify();
      if (notifyEntregas) context.read<EntregasRefreshSignal>().notify();
      return true;
    } catch (e) {
      if (!mounted) return false;
      AppTheme.showErrorToast(context, AppErrorMessages.fromException(e));
      return false;
    } finally {
      if (mounted) setState(() => _processingIds.remove(tx.id));
    }
  }

  Future<void> _handleComunicacion(TransaccionResponse tx) async {
    final ofertaId = tx.ordenId;
    if (ofertaId == null) return;
    try {
      final conv = await context.read<ChatService>().getConversacionByOfertaId(
        ofertaId,
      );
      if (!mounted) return;
      if (conv == null) {
        AppTheme.showErrorToast(
          context,
          'No se pudo abrir el chat. Intenta de nuevo.',
        );
        return;
      }
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ConversacionScreen(conversacion: conv),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, AppErrorMessages.fromException(e));
    }
  }

  String get _labelEstadoFiltro => switch (widget.estadoFiltro) {
    EstadoTransaccion.pendiente => 'Pendientes',
    EstadoTransaccion.validada => 'Pagadas',
    EstadoTransaccion.anulada => 'Anuladas',
  };

  String get _tituloAppBar => widget.isEmbedded ? 'Cobra' : _labelEstadoFiltro;

  /// "Aceptados"/"Anulados" no filtran esta pantalla: empujan otra
  /// instancia con ese estado fijo, sin marca de selección.
  void _abrirHistorial(EstadoTransaccion estado) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PagosProveedorScreen(estadoFiltro: estado),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: _tituloAppBar,
      backgroundColor: AppTheme.surfaceSubtle,
      actions: widget.isEmbedded
          ? [
              AppFilterButton(
                groups: [
                  AppFilterGroup(
                    title: 'Ver Comprobantes',
                    options: [
                      AppFilterOption(
                        label: 'Aceptados',
                        icon: LucideIcons.checkCircle,
                        onTap: () =>
                            _abrirHistorial(EstadoTransaccion.validada),
                      ),
                      AppFilterOption(
                        label: 'Anulados',
                        icon: LucideIcons.xCircle,
                        onTap: () => _abrirHistorial(EstadoTransaccion.anulada),
                      ),
                    ],
                  ),
                ],
              ),
            ]
          : null,
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _items.isEmpty) {
      return const ColoredBox(
        color: AppTheme.surfaceSubtle,
        child: _PagoSkeleton(),
      );
    }
    if (_errorMessage != null) return _buildErrorState();
    if (_items.isEmpty) return _buildEmptyState();

    return ColoredBox(
      color: AppTheme.surfaceSubtle,
      child: ResponsivePhotoStack(
        items: [for (final tx in _items) _buildPagoCard(tx)],
        onRefresh: _loadFirst,
        controller: _scrollController,
        footer: _isLoadingMore ? _buildLoadingMore() : null,
      ),
    );
  }

  Widget _buildPagoCard(TransaccionResponse tx) {
    return _PagoCard(
      tx: tx,
      pedidoDistintivo: _distintivosOrdenes[tx.ordenId] ?? 'Pago #${tx.id}',
      nombreCliente:
          _clienteNombres[tx.clienteId] ?? 'Cliente #${tx.clienteId}',
      comprobanteBytes: _comprobanteBytes[tx.id],
      ofertaBytes: _ofertaBytes[tx.id],
      loadingImage: !_imageResolved.contains(tx.id),
      comprobanteLoadFailed: _comprobanteLoadFailed.contains(tx.id),
      processingAction: _processingIds.contains(tx.id),
      onAceptar: () => _handleAceptar(tx),
      onAnular: () => _handleAnular(tx),
    );
  }

  Widget _buildLoadingMore() {
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: AppTheme.scale(context, AppTheme.spacing20),
              height: AppTheme.scale(context, AppTheme.spacing20),
              child: const CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.primaryColor,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
            Text(
              'Cargando más...',
              style: AppTheme.bodyMedium.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return AppRefreshIndicator(
      onRefresh: _loadFirst,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: AppTheme.emptyStateBoxHeight,
            child: const AppEmptyState(
              icon: LucideIcons.banknote,
              title: 'Sin pagos recibidos',
              subtitle: 'Desliza hacia abajo para actualizar',
              circleBackground: false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return AppRefreshIndicator(
      onRefresh: _loadFirst,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: AppTheme.emptyStateBoxHeight,
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing18),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      LucideIcons.circleAlert,
                      size: AppTheme.icon48,
                      color: AppTheme.primaryColor,
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    Text(
                      _errorMessage ?? 'Error al cargar pagos',
                      style: AppTheme.bodyLarge,
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    ElevatedButton.icon(
                      onPressed: _loadFirst,
                      icon: const Icon(
                        LucideIcons.refreshCw,
                        size: AppTheme.icon18,
                      ),
                      label: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Color _colorEstado(EstadoTransaccion e) => switch (e) {
  EstadoTransaccion.pendiente => AppTheme.warningColor,
  EstadoTransaccion.validada => AppTheme.secondaryColor,
  EstadoTransaccion.anulada => AppTheme.errorColor,
};

class _PagoCard extends StatelessWidget {
  final TransaccionResponse tx;
  final String pedidoDistintivo;
  final String nombreCliente;
  final Uint8List? comprobanteBytes;
  final Uint8List? ofertaBytes;
  final bool loadingImage;
  final bool comprobanteLoadFailed;
  final bool processingAction;
  final VoidCallback onAceptar;
  final VoidCallback onAnular;

  const _PagoCard({
    required this.tx,
    required this.pedidoDistintivo,
    required this.nombreCliente,
    required this.comprobanteBytes,
    required this.ofertaBytes,
    required this.loadingImage,
    required this.comprobanteLoadFailed,
    required this.processingAction,
    required this.onAceptar,
    required this.onAnular,
  });

  bool get _esPagoLocal => tx.esPagoLocal;
  Uint8List? get _displayBytes => comprobanteBytes ?? ofertaBytes;
  bool get _isPendiente => tx.estado == EstadoTransaccion.pendiente;

  /// Explica qué es la foto: casi siempre un comprobante a validar. Si se
  /// muestra la foto de oferta por fallo de descarga, lo deja claro.
  String? get _imageBadgeLabel {
    if (_esPagoLocal) return 'Reserva en el local — sin comprobante';
    if (comprobanteBytes != null) {
      return 'Comprobante enviado por $nombreCliente';
    }
    if (comprobanteLoadFailed) return 'Comprobante no disponible';
    return null;
  }

  IconData? get _imageBadgeIcon {
    if (_esPagoLocal) return LucideIcons.store;
    if (comprobanteBytes != null) return LucideIcons.fileText;
    if (comprobanteLoadFailed) return LucideIcons.circleAlert;
    return null;
  }

  bool get _isWarningBadge =>
      !_esPagoLocal && comprobanteBytes == null && comprobanteLoadFailed;

  String get _tipoPagoLabel =>
      _esPagoLocal ? 'Pago en el local' : 'Transferencia';

  String _formatFecha(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw.length >= 10 ? raw.substring(0, 10) : raw);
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
    } catch (_) {
      return '-';
    }
  }

  /// Badge de estado (extremo derecho de la fila de total/tipo de pago) —
  /// mismo lenguaje visual que el badge "Creado/Expira" de "Oferta".
  Widget _buildEstadoBadge(BuildContext context) {
    return PhotoCardBadge(
      label: tx.estado.label,
      color: _colorEstado(tx.estado),
    );
  }

  Widget _buildPedidoRow(BuildContext context) {
    return Text(
      pedidoDistintivo,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppTheme.onDarkTitle.copyWith(
        fontFamily: AppTheme.fontFamily,
        color: AppTheme.white,
        fontSize: AppTheme.scaleText(context, 13),
      ),
    );
  }

  Widget _buildComprobanteHint(BuildContext context) {
    final color = _isWarningBadge ? AppTheme.warningColor : AppTheme.white;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (_imageBadgeIcon != null) ...[
          Icon(
            _imageBadgeIcon,
            size: AppTheme.scale(context, AppTheme.icon12),
            color: color,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
        ],
        Flexible(
          child: Text(
            _imageBadgeLabel!,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.captionStrong.copyWith(
              fontFamily: AppTheme.fontFamily,
              fontWeight: FontWeight.w700,
              color: color,
              fontSize: AppTheme.scaleText(context, 12),
            ),
          ),
        ),
      ],
    );
  }

  ///  total a cobrar (izquierda), tipo de pago y estado (derecha).
  Widget _buildTotalRow(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTheme.scale(context, AppTheme.spacing6),
      runSpacing: AppTheme.scale(context, AppTheme.spacing4),
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              'Total a cobrar: ',
              style: AppTheme.captionStrong.copyWith(
                fontFamily: AppTheme.fontFamily,
                color: AppTheme.white,
                fontWeight: FontWeight.w700,
                fontSize: AppTheme.scaleText(context, 12),
              ),
            ),
            Text(
              '\$${tx.montoTotal.toStringAsFixed(2)}',
              style: AppTheme.onDarkTitle.copyWith(
                fontFamily: AppTheme.fontFamily,
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 12),
              ),
            ),
          ],
        ),
        Text(
          _tipoPagoLabel,
          style: AppTheme.captionStrong.copyWith(
            fontFamily: AppTheme.fontFamily,
            fontWeight: FontWeight.w700,
            color: AppTheme.white,
            fontSize: AppTheme.scaleText(context, 12),
          ),
        ),
        _buildEstadoBadge(context),
      ],
    );
  }

  Widget _buildFechaRow(BuildContext context) {
    return Text(
      _formatFecha(tx.fechaPago),
      textAlign: TextAlign.center,
      style: AppTheme.captionStrong.copyWith(
        fontFamily: AppTheme.fontFamily,
        fontWeight: FontWeight.w700,
        color: AppTheme.white,
        fontSize: AppTheme.scaleText(context, 12),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _displayBytes;
    final mostrarComprobanteHint =
        !loadingImage && bytes != null && _imageBadgeLabel != null;

    final card = ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          loadingImage
              ? Container(
                  color: AppTheme.surfaceSubtle,
                  child: const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                  ),
                )
              : bytes != null
              ? BlurredCoverImage(image: MemoryImage(bytes))
              : Container(
                  color: AppTheme.surfaceSubtle,
                  child: const Center(
                    child: Icon(
                      LucideIcons.imageOff,
                      color: AppTheme.textTertiary,
                      size: AppTheme.icon32,
                    ),
                  ),
                ),

          const IgnorePointer(
            child: DecoratedBox(decoration: AppTheme.fullscreenCardScrim),
          ),

          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing9),
            left: AppTheme.scale(context, AppTheme.spacing9),
            right: AppTheme.scale(context, AppTheme.spacing9),
            child: IgnorePointer(
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing9),
                  vertical: AppTheme.scale(context, AppTheme.spacing6),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.summaryCardBackground,
                  borderRadius: BorderRadius.circular(AppTheme.radius12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildPedidoRow(context),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    if (mostrarComprobanteHint) ...[
                      _buildComprobanteHint(context),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing5),
                      ),
                    ],
                    // Rotulado explícito como "Total a cobrar": `montoTotal`
                    // siempre es el monto completo, envío incluido.
                    _buildTotalRow(context),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    _buildFechaRow(context),
                  ],
                ),
              ),
            ),
          ),

          Positioned.fill(
            child: Semantics(
              button: true,
              label: 'Ver la foto en grande',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: bytes != null
                    ? () => AppImageViewer.showMemory(context, bytes)
                    : null,
              ),
            ),
          ),
          // Abajo: solo los íconos de acción.
          if (_isPendiente)
            Positioned(
              left: 0,
              right: 0,
              bottom: AppTheme.scale(context, AppTheme.spacing24),
              child: Center(
                child: IgIconsPill(
                  children: [
                    IgIconButton(
                      icon: LucideIcons.xCircle,
                      label: 'Anular',
                      color: AppTheme.black,
                      size: AppTheme.scale(context, AppTheme.icon20),
                      onTap: processingAction ? null : onAnular,
                    ),
                    IgIconButton(
                      icon: LucideIcons.checkCircle,
                      label: 'Aceptar',
                      color: AppTheme.black,
                      size: AppTheme.scale(context, AppTheme.icon20),
                      onTap: processingAction ? null : onAceptar,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

    return card;
  }
}

class _PagoSkeleton extends StatefulWidget {
  const _PagoSkeleton();

  @override
  State<_PagoSkeleton> createState() => _PagoSkeletonState();
}

class _PagoSkeletonState extends State<_PagoSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = Tween<double>(
      begin: 0.25,
      end: 0.55,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, _) => ListView.builder(
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing8),
        ),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 7,
        itemBuilder: (_, _) => _buildSkeletonTile(_anim.value),
      ),
    );
  }

  Widget _buildSkeletonTile(double o) {
    return Container(
      margin: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing14)),
      decoration: BoxDecoration(
        color: AppTheme.white,
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.shadowSmall,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _Bone(
                  width: double.infinity,
                  height: 15,
                  radius: 4,
                  opacity: o,
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              _Bone(width: 60, height: 11, radius: 4, opacity: o),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing7)),
          _Bone(width: 70, height: 14, radius: 4, opacity: o),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing7)),
          _Bone(
            width: double.infinity,
            height: 11,
            radius: 4,
            opacity: o * 0.7,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          _Bone(width: 100, height: 11, radius: 4, opacity: o * 0.5),
        ],
      ),
    );
  }
}

class _Bone extends StatelessWidget {
  final double width;
  final double height;
  final double radius;
  final double opacity;

  const _Bone({
    required this.width,
    required this.height,
    required this.radius,
    required this.opacity,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width == double.infinity ? null : AppTheme.scale(context, width),
      height: AppTheme.scale(context, height),
      decoration: BoxDecoration(
        color: AppTheme.textSecondary.withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
