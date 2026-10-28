import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/screens/crear_oferta_screen.dart';
import 'package:tienda_bolsillo/screens/orden_proveedor_screen.dart';
import 'package:tienda_bolsillo/screens/request_detail_screen.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/estado_chip.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/photo_card_badge.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/widgets/responsive_photo_stack.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Ofertas que el proveedor ya envió, filtradas por estado. Se llega acá
/// siempre con un [estadoFiltro] concreto -- no hay switcher acá.
class MisOfertasProveedorScreen extends StatefulWidget {
  final EstadoOfertaEnum estadoFiltro;
  const MisOfertasProveedorScreen({
    super.key,
    this.estadoFiltro = EstadoOfertaEnum.activo,
  });

  @override
  State<MisOfertasProveedorScreen> createState() =>
      _MisOfertasProveedorScreenState();
}

class _MisOfertasProveedorScreenState extends State<MisOfertasProveedorScreen> {
  final OfertaService _service = OfertaService();
  final ClienteService _clienteService = ClienteService();
  final SolicitudService _solicitudService = SolicitudService();
  final TransaccionService _txService = TransaccionService();
  final ScrollController _scrollController = ScrollController();

  final Map<int, EstadoTransaccion> _txEstadoCache = {};

  List<OfertaListItem> _ofertas = [];
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  String? _error;
  int _currentPage = 1;
  int _totalPages = 1;

  final Map<int, Uint8List> _imageCache = {};
  // Cache: solicitudId -> imageBytes (para no repetir llamadas)
  final Map<int, Uint8List> _solicitudImageCache = {};
  final Map<int, String> _solicitudTitulos = {};

  // Ofertas con una cancelación en vuelo: bloquea el ícono "Cancelar" de esa
  // tarjeta para que un doble-tap (o dos toques rápidos mientras el primer
  // diálogo de confirmación todavía no cerró) no dispare dos llamadas a
  // cancelOffer. El backend igual las resuelve bien (la segunda choca con
  // un 409 porque la oferta ya no está en estado cancelable), pero no hay
  // razón para dejarle pegarle a ese error evitable.
  final Set<int> _cancelandoIds = {};

  static const int _pageSize = 10;

  PedidosRefreshSignal? _pedidosSignal;
  PagosRefreshSignal? _pagosSignal;
  EntregasRefreshSignal? _entregasSignal;
  OfertasRefreshSignal? _ofertasSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load(refresh: true);
    _pedidosSignal = context.read<PedidosRefreshSignal>()
      ..addListener(_onRemoteEvent);
    _pagosSignal = context.read<PagosRefreshSignal>()
      ..addListener(_onRemoteEvent);
    _entregasSignal = context.read<EntregasRefreshSignal>()
      ..addListener(_onRemoteEvent);
    // Sin esto, el cliente aceptando/rechazando una de mis ofertas (desde
    // "aceptar_oferta_panel.dart"/"oferta_pendiente_card.dart") no se
    // reflejaba acá hasta el próximo poll manual o resume.
    _ofertasSignal = context.read<OfertasRefreshSignal>()
      ..addListener(_onRemoteEvent);
  }

  void _onRemoteEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _load(refresh: true, silent: _ofertas.isNotEmpty);
    });
  }

  @override
  void dispose() {
    _pedidosSignal?.removeListener(_onRemoteEvent);
    _pagosSignal?.removeListener(_onRemoteEvent);
    _entregasSignal?.removeListener(_onRemoteEvent);
    _ofertasSignal?.removeListener(_onRemoteEvent);
    _refreshDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _service.dispose();
    _solicitudService.dispose();
    _txService.dispose();
    super.dispose();
  }

  Future<void> _loadTxEstadosAsync(List<OfertaListItem> items) async {
    final accepted = items.where((o) => o.estaAceptada).toList();
    if (accepted.isEmpty) return;

    try {
      const pageSize = 100;
      final allTx = <TransaccionResponse>[];
      var page = 1;
      while (true) {
        final result = await _txService.getTransaccionesByProveedor(
          page: page,
          limit: pageSize,
        );
        allTx.addAll(result.items);
        if (page >= result.totalPages) break;
        page++;
      }
      final txByOrden = {
        for (final tx in allTx)
          if (tx.ordenId != null) tx.ordenId!: tx.estado,
      };
      bool changed = false;
      for (final oferta in accepted) {
        final estado = txByOrden[oferta.id];
        if (estado != null && _txEstadoCache[oferta.id] != estado) {
          _txEstadoCache[oferta.id] = estado;
          changed = true;
        }
      }
      if (changed && mounted) setState(() {});
    } catch (_) {}
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      if (!_isLoading && !_isLoadingMore && _currentPage < _totalPages) {
        _currentPage++;
        _load();
      }
    }
  }

  Future<void> _load({bool refresh = false, bool silent = false}) async {
    if (refresh) {
      if (_isLoading || _isRefreshing) return;
    } else {
      if (_isLoading || _isLoadingMore || _isRefreshing) return;
    }

    if (refresh) _currentPage = 1;

    if (!silent) {
      setState(() {
        if (refresh) {
          _error = null;

          if (_ofertas.isEmpty) {
            _isLoading = true;
          } else {
            _isRefreshing = true;
          }
        } else {
          _isLoadingMore = true;
        }
      });
    }

    try {
      final response = await _service.getMyOffers(
        page: _currentPage,
        limit: _pageSize,
        estados: _estadosParaFiltro,
      );
      if (!mounted) return;

      final items = response.items
          .where(
            (o) =>
                o.estado != EstadoOfertaEnum.inactivo &&
                o.estado != EstadoOfertaEnum.cancelada,
          )
          .toList();

      setState(() {
        if (refresh) {
          _ofertas = items;
        } else {
          _ofertas.addAll(items);
        }
        _totalPages = response.totalPages;
        _isLoading = false;
        _isRefreshing = false;
        _isLoadingMore = false;
      });

      _loadImagesAsync(items);
      _loadTxEstadosAsync(items);
    } on OfertaException catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
        _isRefreshing = false;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = 'Error inesperado. Intenta de nuevo.';
        _isLoading = false;
        _isRefreshing = false;
        _isLoadingMore = false;
      });
    }
  }

  Future<void> _loadImagesAsync(List<OfertaListItem> items) async {
    for (final oferta in items) {
      if (_imageCache.containsKey(oferta.id)) continue;
      try {
        Uint8List? bytes;

        if (oferta.imagenId != null) {
          // Imagen propia de la oferta
          bytes = await _service.getOfferImageBytes(oferta.imagenId!);

          // Cachear nombre del cliente si aún no lo tenemos
          if (!_solicitudTitulos.containsKey(oferta.solicitudId)) {
            final solicitud = await _solicitudService.getRequestById(
              oferta.solicitudId,
            );
            _solicitudTitulos[oferta.solicitudId] = await _fetchClienteNombre(
              solicitud.clienteId,
            );
          }
        } else {
          // Fallback: imagen de la solicitud (y cachear nombre del cliente)
          if (!_solicitudImageCache.containsKey(oferta.solicitudId) ||
              !_solicitudTitulos.containsKey(oferta.solicitudId)) {
            final solicitud = await _solicitudService.getRequestById(
              oferta.solicitudId,
            );
            _solicitudTitulos[oferta.solicitudId] = await _fetchClienteNombre(
              solicitud.clienteId,
            );
            if (solicitud.imagenId != null) {
              _solicitudImageCache[oferta.solicitudId] = await _solicitudService
                  .getRequestImageBytes(solicitud.imagenId!);
            }
          }
          bytes = _solicitudImageCache[oferta.solicitudId];
        }

        if (mounted) {
          setState(() {
            if (bytes != null) _imageCache[oferta.id] = bytes;
          });
        }
      } catch (_) {}
    }
  }

  Future<String> _fetchClienteNombre(int clienteId) async {
    try {
      final cliente = await _clienteService.getCustomerById(clienteId);
      return cliente.nombreCompleto;
    } catch (_) {
      return 'Cliente #$clienteId';
    }
  }

  /// Se movió acá para no obligar a entrar al detalle solo para actualizar
  /// una oferta pendiente; pide el estado fresco antes de navegar.
  Future<void> _navigateToEditarOferta(OfertaListItem oferta) async {
    try {
      final fresh = await _service.getOfferById(oferta.id);
      if (fresh.estado != EstadoOfertaEnum.activo) {
        if (!mounted) return;
        AppTheme.showErrorToast(
          context,
          'Esta oferta ya no se puede editar — el cliente ya respondió.',
        );
        await _load(refresh: true);
        return;
      }
    } catch (_) {
      // Si la verificación falla (ej. sin red), no bloqueamos la edición:
      // el backend igual la rechaza con un error claro si corresponde.
    }
    if (!mounted) return;

    final result = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => CrearOfertaScreen(
          solicitudId: oferta.solicitudId,
          ofertaId: oferta.id,
        ),
      ),
    );
    if (result == true && mounted) {
      await _load(refresh: true);
    }
  }

  /// Misma razón que [_navigateToEditarOferta]: cancelar era la única otra
  /// acción que obligaba a entrar al detalle.
  Future<void> _handleCancelarOferta(OfertaListItem oferta) async {
    // Bloquea el ícono ANTES del diálogo de confirmación: dos toques
    // rápidos sobre "Cancelar" en la misma tarjeta podían abrir dos
    // diálogos (o confirmar dos veces por reflejo) y disparar dos
    // cancelOffer para la misma oferta.
    if (_cancelandoIds.contains(oferta.id)) return;
    setState(() => _cancelandoIds.add(oferta.id));

    try {
      final confirmed = await AppDialog.warn(
        context,
        title: 'Cancelar oferta',
        message: '¿Deseas cancelar esta oferta? El cliente dejará de verla.',
        confirmLabel: 'Cancelar oferta',
        cancelLabel: 'Volver',
        icon: LucideIcons.xCircle,
        iconColor: AppTheme.errorColor,
        confirmColor: AppTheme.errorColor,
      );
      if (!confirmed || !mounted) return;

      await _service.cancelOffer(oferta.id);
      if (!mounted) return;
      AppTheme.showSuccessToast(context, 'Oferta cancelada correctamente.');
      // El pedido vuelve a aparecer como disponible para ofertar -- sin
      // esto el badge "Oferta" no reflejaba que volvió a estar disponible.
      context.read<PedidosRefreshSignal>().notify();
      await _load(refresh: true);
    } on OfertaException catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, e.message);
    } finally {
      if (mounted) setState(() => _cancelandoIds.remove(oferta.id));
    }
  }

  void _navigateToDetalle(OfertaListItem oferta) {
    if (oferta.estaAceptada) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => OrdenProveedorScreen(
            ofertaId: oferta.id,
            tituloSolicitud: _solicitudTitulos[oferta.solicitudId],
          ),
        ),
      );
      return;
    }

    final solicitudItem = SolicitudListItem(
      id: oferta.solicitudId,
      titulo:
          _solicitudTitulos[oferta.solicitudId] ??
          'Pedido #${oferta.solicitudId}',
      descripcion: '',
      tipoSolicitud: TipoSolicitudEnum.producto,
      imagenId: null,
      estado: EstadoSolicitudEnum.activo,
      cantidadOfertas: 0,
      createdAt: oferta.createdAt,
      updatedAt: oferta.updatedAt,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RequestDetailScreen(
          solicitud: solicitudItem,
          existingOffer: oferta,
        ),
      ),
    );
  }

  String get _tituloAppBar => switch (widget.estadoFiltro) {
    EstadoOfertaEnum.aceptada => 'Aceptadas',
    EstadoOfertaEnum.activo => 'Esperando cliente',
    _ => 'Mis ofertas',
  };

  /// "Aceptadas" es el historial completo de lo que el cliente eligió, no
  /// solo la rebanada que sigue esperando el pago -- sin esto, apenas se
  /// completaba una entrega (EN_PROCESO/COMPLETADA) la oferta desaparecía de
  /// esta pestaña, aunque siguiera siendo, a todos los efectos, "aceptada".
  List<EstadoOfertaEnum> get _estadosParaFiltro =>
      switch (widget.estadoFiltro) {
        EstadoOfertaEnum.aceptada => const [
          EstadoOfertaEnum.aceptada,
          EstadoOfertaEnum.enProceso,
          EstadoOfertaEnum.completada,
        ],
        _ => [widget.estadoFiltro],
      };

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: _tituloAppBar,
      backgroundColor: AppTheme.surfaceSubtle,
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading || _isRefreshing) {
      return const ColoredBox(
        color: AppTheme.surfaceSubtle,
        child: _OfertaProveedorSkeleton(),
      );
    }
    if (_error != null) return _buildError();

    return _ofertas.isEmpty ? _buildEmpty() : _buildList();
  }

  Widget _buildList() {
    return ColoredBox(
      color: AppTheme.surfaceSubtle,
      child: ResponsivePhotoStack(
        items: [
          for (final oferta in _ofertas)
            _OfertaCard(
              oferta: oferta,
              imageBytes: _imageCache[oferta.id],
              tituloSolicitud: _solicitudTitulos[oferta.solicitudId],
              txEstado: _txEstadoCache[oferta.id],
              cancelando: _cancelandoIds.contains(oferta.id),
              onTap: () => _navigateToDetalle(oferta),
              onActualizar: () => _navigateToEditarOferta(oferta),
              onCancelar: () => _handleCancelarOferta(oferta),
            ),
        ],
        onRefresh: () => _load(refresh: true),
        controller: _scrollController,
        footer: _isLoadingMore ? _buildLoadingMoreIndicator() : null,
      ),
    );
  }

  Widget _buildLoadingMoreIndicator() {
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

  Widget _buildEmpty() {
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      color: AppTheme.primaryColor,
      child: ListView(
        children: [
          SizedBox(
            height: AppTheme.emptyStateBoxHeight,
            child: const AppEmptyState(
              icon: LucideIcons.handshake,
              title: ' Aun no tienes ofertas enviadas',
              subtitle: 'Desliza hacia abajo para actualizar',
              circleBackground: false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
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
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: AppTheme.scaleText(context, 16),
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
            SizedBox(
              width: AppTheme.scale(context, 150),
              child: ElevatedButton(
                onPressed: () => _load(refresh: true),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                    Text('Reintentar'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfertaCard extends StatelessWidget {
  final OfertaListItem oferta;
  final Uint8List? imageBytes;
  final String? tituloSolicitud;
  final EstadoTransaccion? txEstado;
  final VoidCallback onTap;
  final VoidCallback onActualizar;
  final VoidCallback onCancelar;
  final bool cancelando;

  const _OfertaCard({
    required this.oferta,
    required this.onTap,
    required this.onActualizar,
    required this.onCancelar,
    this.imageBytes,
    this.tituloSolicitud,
    this.txEstado,
    this.cancelando = false,
  });

  @override
  Widget build(BuildContext context) {
    final (estadoColor, estadoLabel) = _estadoInfo(oferta.estado);
    final isWaiting = oferta.estado == EstadoOfertaEnum.activo;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildImage(),
          const IgnorePointer(
            child: DecoratedBox(decoration: AppTheme.fullscreenCardScrim),
          ),
          // Capa de tap dedicada para ampliar la foto: va debajo de los
          // badges y el texto, que siguen respondiendo a sus propios taps.
          Positioned.fill(
            // Capa de toque invisible sobre la foto: sin etiqueta el lector
            // de pantalla anunciaba un botón sin nombre que ocupa la tarjeta.
            child: Semantics(
              button: true,
              label: 'Ver la foto en grande',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: imageBytes != null
                    ? () => AppImageViewer.showMemory(context, imageBytes!)
                    : null,
              ),
            ),
          ),

          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing10),
            left: AppTheme.scale(context, AppTheme.spacing10),
            child: IgnorePointer(
              child: PhotoCardBadge(label: estadoLabel, color: estadoColor),
            ),
          ),
          if (oferta.estaAceptada && txEstado != null)
            Positioned(
              top: AppTheme.scale(context, 42),
              left: AppTheme.scale(context, AppTheme.spacing10),
              child: IgnorePointer(child: _buildTxBadge(context, txEstado!)),
            ),

          // Solo mientras el cliente no respondió: una vez aceptada, la
          // gestión pasa a "Orden" y estas dos acciones ya no aplican.
          if (isWaiting)
            Positioned(
              top: AppTheme.scale(context, AppTheme.spacing10),
              right: AppTheme.scale(context, AppTheme.spacing10),
              child: _buildAccionesPill(context),
            ),

          // Bloque de texto: sigue navegando al detalle, ahora que tocar la
          // foto abre el zoom en vez de navegar.
          Positioned(
            left: AppTheme.scale(context, AppTheme.spacing12),
            right: AppTheme.scale(context, AppTheme.spacing12),
            bottom: AppTheme.scale(context, AppTheme.spacing10),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tituloSolicitud ?? 'Pedido #${oferta.solicitudId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.white,
                      fontSize: AppTheme.scaleText(context, 14),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                  Text(
                    oferta.estaAceptada
                        ? '\$${oferta.montoMostrado.toStringAsFixed(2)}'
                        : 'Desde \$${oferta.totalMinimo.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: AppTheme.white,
                      fontSize: AppTheme.scaleText(context, 14),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
                  Text(
                    oferta.descripcion,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.white.withValues(alpha: 0.85),
                      fontSize: AppTheme.scaleText(context, 12),
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isWaiting ? LucideIcons.hourglass : LucideIcons.clock,
                        size: AppTheme.icon13,
                        color: AppTheme.white,
                      ),
                      SizedBox(
                        width: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      isWaiting
                          ? LiveTicker(
                              builder: (context) => Text(
                                _waitingLabel(oferta.createdAt),
                                style: TextStyle(
                                  color: AppTheme.white,
                                  fontSize: AppTheme.scaleText(context, 12),
                                ),
                              ),
                            )
                          : Text(
                              _formatDate(oferta.createdAt),
                              style: TextStyle(
                                color: AppTheme.white,
                                fontSize: AppTheme.scaleText(context, 12),
                              ),
                            ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Mismo lenguaje visual que "Descartar/Ofertar" en la tab de
  /// solicitudes: píldora blanca flotante con dos íconos.
  Widget _buildAccionesPill(BuildContext context) {
    return IgIconsPill(
      children: [
        IgIconButton(
          icon: LucideIcons.xCircle,
          label: 'Cancelar',
          color: AppTheme.black,
          size: AppTheme.scale(context, AppTheme.icon20),
          onTap: cancelando ? null : onCancelar,
        ),
        IgIconButton(
          icon: LucideIcons.fileEdit,
          label: 'Actualizar',
          color: AppTheme.black,
          size: AppTheme.scale(context, AppTheme.icon20),
          onTap: onActualizar,
        ),
      ],
    );
  }

  Widget _buildImage() {
    if (imageBytes != null) {
      return BlurredCoverImage(
        image: MemoryImage(imageBytes!),
        errorBuilder: (context, error, stack) => _buildPlaceholder(),
      );
    }
    return _buildPlaceholder();
  }

  Widget _buildPlaceholder() {
    return Container(
      color: AppTheme.surfaceSubtle,
      child: const Center(
        child: Icon(
          LucideIcons.image,
          size: AppTheme.icon48,
          color: AppTheme.textTertiary,
        ),
      ),
    );
  }

  Widget _buildTxBadge(BuildContext context, EstadoTransaccion estado) {
    final (color, icon, label) = switch (estado) {
      EstadoTransaccion.pendiente => (
        AppTheme.warningColor,
        LucideIcons.receiptText,
        'Validar comprobante',
      ),
      EstadoTransaccion.validada => (
        AppTheme.successColor,
        LucideIcons.truck,
        'Gestionar entrega',
      ),
      EstadoTransaccion.anulada => (
        AppTheme.warningColor,
        LucideIcons.upload,
        'Esperando nuevo comprobante',
      ),
    };
    return EstadoChip(label: label, color: color, icon: icon);
  }

  (Color, String) _estadoInfo(EstadoOfertaEnum estado) {
    return switch (estado) {
      EstadoOfertaEnum.activo => (AppTheme.warningColor, 'En espera'),
      EstadoOfertaEnum.reservada => (AppTheme.primaryColor, 'Por confirmar'),
      EstadoOfertaEnum.enEspera => (AppTheme.textTertiary, 'En pausa'),
      EstadoOfertaEnum.aceptada => (AppTheme.secondaryColor, 'Aceptada'),
      EstadoOfertaEnum.enProceso => (AppTheme.secondaryColor, 'En proceso'),
      EstadoOfertaEnum.completada => (AppTheme.successColor, 'Cerrado'),
      EstadoOfertaEnum.inactivo => (AppTheme.textTertiary, 'Inactiva'),
      EstadoOfertaEnum.cancelada => (AppTheme.errorColor, 'Cancelada'),
      EstadoOfertaEnum.rechazada => (AppTheme.errorColor, 'Rechazada'),
    };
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

  String _waitingLabel(DateTime sentAt) {
    final diff = DateTime.now().difference(sentAt);
    if (diff.inMinutes < 60) return 'Enviada hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Enviada hace ${diff.inHours}h';
    if (diff.inDays == 1) return 'Esperando 1 día';
    if (diff.inDays < 30) return 'Esperando ${diff.inDays} días';
    return 'Enviada el ${_formatDate(sentAt)}';
  }
}

class _OfertaProveedorSkeleton extends StatefulWidget {
  const _OfertaProveedorSkeleton();

  @override
  State<_OfertaProveedorSkeleton> createState() =>
      _OfertaProveedorSkeletonState();
}

class _OfertaProveedorSkeletonState extends State<_OfertaProveedorSkeleton>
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
      builder: (context, _) {
        return ListView.builder(
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 6,
          itemBuilder: (context, _) => _buildSkeletonCard(_anim.value),
        );
      },
    );
  }

  Widget _buildSkeletonCard(double opacity) {
    return Container(
      margin: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing6),
      ),
      height: AppTheme.scale(context, 190),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.textSecondary.withValues(alpha: opacity * 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _Bone(
            width: 56,
            height: AppTheme.spacing20,
            radius: AppTheme.radius10,
            opacity: opacity,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          _Bone(
            width: 160,
            height: AppTheme.spacing15,
            radius: AppTheme.radius4,
            opacity: opacity,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          _Bone(
            width: double.infinity,
            height: AppTheme.spacing12,
            radius: AppTheme.radius4,
            opacity: opacity * 0.7,
          ),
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
