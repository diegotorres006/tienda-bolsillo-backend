import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/controllers/mis_solicitudes_controller.dart';
import 'package:tienda_bolsillo/screens/buscar_producto_screen.dart';
import 'package:tienda_bolsillo/screens/solicitud_detalle_screen.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/photo_card_badge.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/widgets/responsive_photo_stack.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class MisPedidosScreen extends StatefulWidget {
  final SolicitudFilter? estadoFiltro;

  const MisPedidosScreen({super.key, this.estadoFiltro});

  @override
  State<MisPedidosScreen> createState() => _MisPedidosScreenState();
}

class _MisPedidosScreenState extends State<MisPedidosScreen> {
  late MisSolicitudesController _controller;
  final ScrollController _scrollController = ScrollController();

  OfertasRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _controller = MisSolicitudesController(
      solicitudService: SolicitudService(),
      initialFilter: widget.estadoFiltro,
    );
    _scrollController.addListener(_onScroll);
    Future.microtask(() async {
      await _controller.loadSolicitudes();
      if (!mounted) return;
      _autoLoadIfNoScroll();
    });
    _refreshSignal = context.read<OfertasRefreshSignal>()
      ..addListener(_onOfertaEvent);
  }

  void _onOfertaEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final silent = _controller.allItems.isNotEmpty;
      // resetPagination() borra la lista de inmediato -- en un refresh
      // silencioso eso causaría el mismo parpadeo que se quiere evitar.
      if (!silent) _controller.resetPagination();
      _controller.loadSolicitudes(silent: silent);
    });
  }

  @override
  void dispose() {
    _refreshSignal?.removeListener(_onOfertaEvent);
    _refreshDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      if (!_controller.isLoading &&
          !_controller.isLoadingMore &&
          _controller.hasNextPage) {
        _controller.loadMore().then((_) => _autoLoadIfNoScroll());
      }
    }
  }

  void _autoLoadIfNoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_scrollController.hasClients) return;
      if (!_controller.hasNextPage) return;
      if (_controller.isLoading || _controller.isLoadingMore) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 10) {
        _controller.loadMore().then((_) => _autoLoadIfNoScroll());
      }
    });
  }

  bool _puedeRepublicar(EstadoSolicitudEnum estado) =>
      estado == EstadoSolicitudEnum.expirada ||
      estado == EstadoSolicitudEnum.cancelada;

  bool _puedeCancelar(EstadoSolicitudEnum estado) =>
      estado == EstadoSolicitudEnum.activo;

  bool _puedeActualizar(EstadoSolicitudEnum estado) =>
      estado == EstadoSolicitudEnum.activo;

  Future<void> _handleCancelar(SolicitudListItem item) async {
    final distintivo = pedidoDistintivo(id: item.id, titulo: item.titulo);
    final confirmed = await AppDialog.warn(
      context,
      title: 'Cancelar pedido',
      message:
          '¿Deseas cancelar "$distintivo"?\n\nYa no recibirás nuevas ofertas para esta petición.',
      confirmLabel: 'Cancelar pedido',
      cancelLabel: 'Volver',
      icon: LucideIcons.xCircle,
      iconColor: AppTheme.primaryColor,
      confirmColor: AppTheme.primaryColor,
    );
    if (!confirmed || !mounted) return;

    try {
      await SolicitudService().closeRequest(item.id);
      if (!mounted) return;
      AppTheme.showSuccessToast(
        context,
        'El pedido ha sido cancelado. Ya no recibirás más ofertas.',
      );

      _refreshSignal?.notify();
      _controller.resetPagination();
      await _controller.loadSolicitudes();
    } on SolicitudException catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, 'No se pudo cancelar el pedido.');
    }
  }

  Future<void> _handleActualizar(SolicitudListItem item) async {
    final svc = SolicitudService();
    SolicitudResponse? solicitud;
    try {
      solicitud = await svc.getRequestById(item.id);
    } catch (_) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error de carga',
        message: 'No se pudo cargar el pedido.',
      );
      return;
    } finally {
      svc.dispose();
    }
    if (!mounted) return;

    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => BuscarProductoScreen(solicitudEditar: solicitud),
      ),
    );
    if (updated == true && mounted) {
      _controller.resetPagination();
      await _controller.loadSolicitudes();
    }
  }

  Future<void> _handleRepublicar(SolicitudListItem item) async {
    try {
      await SolicitudService().republicarRequest(item.id);
      if (!mounted) return;
      AppTheme.showSuccessToast(
        context,
        'Tu pedido volvió a publicarse. Avisamos a los negocios cercanos.',
      );
      final controller = context.read<MisSolicitudesController>();
      controller.resetPagination();
      await controller.loadSolicitudes();
    } catch (_) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, 'No se pudo republicar el pedido.');
    }
  }

  void _navigateToDetail(int solicitudId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SolicitudDetalleScreen(solicitudId: solicitudId),
      ),
    ).then((deleted) {
      if (!mounted) return;
      if (deleted == true) {
        _controller.resetPagination();
        _controller.loadSolicitudes();
      }
    });
  }

  String get _tituloAppBar => switch (widget.estadoFiltro) {
    SolicitudFilter.activas => 'Activos',
    SolicitudFilter.cerradas => 'Completados',
    SolicitudFilter.canceladas => 'Cancelados',
    SolicitudFilter.expiradas => 'Expirados',
    _ => 'Mis Pedidos',
  };

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _controller,
      child: AppScaffold(
        title: _tituloAppBar,
        actions: widget.estadoFiltro == null
            ? [
                Consumer<MisSolicitudesController>(
                  builder: (context, controller, _) {
                    final loading =
                        controller.isLoading &&
                        controller.currentResponse == null;
                    return AppFilterButton(
                      active:
                          controller.selectedFilter != SolicitudFilter.todas,
                      groups: [
                        AppFilterGroup(
                          options: [
                            for (final (filter, label, icon)
                                in _filtrosSolicitud)
                              AppFilterOption(
                                label: controller.filterCounts[filter] != null
                                    ? '$label (${controller.filterCounts[filter]})'
                                    : label,
                                icon: icon,
                                selected: controller.selectedFilter == filter,
                                enabled: !loading,
                                onTap: () => controller.setFilter(filter),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ]
            : null,
        body: Consumer<MisSolicitudesController>(
          builder: (context, controller, _) {
            // Carga inicial — mostrar skeleton
            if (controller.isLoading && controller.currentResponse == null) {
              return const ColoredBox(
                color: AppTheme.surfaceSubtle,
                child: _SolicitudSkeleton(),
              );
            }

            if (controller.errorMessage != null) {
              return _buildErrorState(controller);
            }

            if (!controller.hasItems &&
                controller.searchQuery.isEmpty &&
                controller.selectedFilter == SolicitudFilter.todas) {
              return _buildEmptyState(controller);
            }

            return ColoredBox(
              color: AppTheme.surfaceSubtle,
              child: controller.filteredItems.isEmpty
                  ? _buildNoResultsState()
                  : ResponsivePhotoStack(
                      items: [
                        for (final item in controller.filteredItems)
                          _SolicitudCard(
                            item: item,
                            onTap: () => _navigateToDetail(item.id),
                            controller: controller,
                            onRepublicar: _puedeRepublicar(item.estado)
                                ? () => _handleRepublicar(item)
                                : null,
                            onCancelar: _puedeCancelar(item.estado)
                                ? () => _handleCancelar(item)
                                : null,
                            onActualizar: _puedeActualizar(item.estado)
                                ? () => _handleActualizar(item)
                                : null,
                          ),
                      ],
                      onRefresh: () async {
                        controller.resetPagination();
                        await controller.loadSolicitudes();
                      },
                      controller: _scrollController,
                      footer: controller.isLoadingMore
                          ? _buildLoadingMoreIndicator()
                          : null,
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildErrorState(MisSolicitudesController controller) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, 32)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: AppTheme.scale(context, 64),
              height: AppTheme.scale(context, 64),
              decoration: BoxDecoration(
                color: AppTheme.errorColor.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.circleAlert,
                color: AppTheme.errorColor,
                size: AppTheme.icon32,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              controller.errorMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: AppTheme.scaleText(context, 15),
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
            ElevatedButton.icon(
              onPressed: () {
                controller.resetPagination();
                controller.loadSolicitudes();
              },
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(MisSolicitudesController controller) {
    return Center(
      child: SizedBox(
        height: AppTheme.emptyStateBoxHeight,
        child: AppEmptyState(
          icon: LucideIcons.clipboardList,
          title: 'Aún no tienes pedidos',
          subtitle: 'Crea un pedido y recibe ofertas\nde negocios cercanos.',
          circleBackground: false,
          action: ElevatedButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/buscar-producto'),
            icon: const Icon(LucideIcons.plus, size: AppTheme.icon16),
            label: const Text('Crear Pedido'),
          ),
        ),
      ),
    );
  }

  Widget _buildNoResultsState() {
    final empty = widget.estadoFiltro != null
        ? const AppEmptyState(
            icon: LucideIcons.archive,
            title: 'Sin pedidos',
            subtitle: 'Desliza hacia abajo para actualizar',
            circleBackground: false,
            iconColor: AppTheme.textTertiary,
          )
        : const AppEmptyState(
            icon: LucideIcons.filterX,
            title: 'Sin resultados',
            subtitle: 'Prueba con otro filtro',
            circleBackground: false,
            iconColor: AppTheme.textTertiary,
          );

    // ListView (no Center/SizedBox suelto) para que AppRefreshIndicator
    // tenga un scrollable del que colgar el gesto.
    return AppRefreshIndicator(
      onRefresh: () async {
        _controller.resetPagination();
        await _controller.loadSolicitudes();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Center(
            child: SizedBox(height: AppTheme.emptyStateBoxHeight, child: empty),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingMoreIndicator() {
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing20),
      ),
      child: Center(
        child: SizedBox(
          width: AppTheme.scale(context, 22),
          height: AppTheme.scale(context, 22),
          child: const CircularProgressIndicator(
            strokeWidth: 2,
            color: AppTheme.primaryColor,
          ),
        ),
      ),
    );
  }
}

// ── Opciones de filtro ──────────────────────────────────────────────────────

// Sin "Todas", "Expiradas" ni "En proceso" — curado para no entorpecer el
// menú con opciones que no se usan.
const _filtrosSolicitud = [
  (SolicitudFilter.activas, 'Activas', LucideIcons.clock),
  (SolicitudFilter.cerradas, 'Completadas', LucideIcons.checkCircle),
  (SolicitudFilter.canceladas, 'Canceladas', LucideIcons.xCircle),
];

// ── Tarjeta de solicitud ──────────────────────────────────────────────────────

class _SolicitudCard extends StatelessWidget {
  final SolicitudListItem item;
  final VoidCallback onTap;
  final MisSolicitudesController controller;

  /// Republicar vive también acá: quien revisa sus pedidos vencidos los
  /// revisa en tanda, sin dos navegaciones extra por pedido.
  final VoidCallback? onRepublicar;

  /// Misma razón que [onRepublicar]: cancelar era la única acción que
  /// obligaba a entrar a "Gestión de Pedido".
  final VoidCallback? onCancelar;

  /// Misma razón que [onCancelar]: editar fotos/descripción/categoría/
  /// ubicación tampoco necesita pasar por "Gestión de Pedido".
  final VoidCallback? onActualizar;

  const _SolicitudCard({
    required this.item,
    required this.onTap,
    required this.controller,
    this.onRepublicar,
    this.onCancelar,
    this.onActualizar,
  });

  @override
  Widget build(BuildContext context) {
    final showOffersDot =
        item.cantidadOfertas > 0 && item.estado == EstadoSolicitudEnum.activo;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildImage(),
          const IgnorePointer(
            child: DecoratedBox(decoration: AppTheme.fullscreenCardScrim),
          ),

          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing10),
            left: AppTheme.scale(context, AppTheme.spacing10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StatusBadge(estado: item.estado),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                _TipoBadge(tipo: item.tipoSolicitud),
              ],
            ),
          ),
          if (showOffersDot)
            Positioned(
              top: AppTheme.scale(context, AppTheme.spacing10),
              right: AppTheme.scale(context, AppTheme.spacing10),
              child: Container(
                width: AppTheme.scale(context, AppTheme.spacing24),
                height: AppTheme.scale(context, AppTheme.spacing24),
                decoration: const BoxDecoration(
                  color: AppTheme.errorColor,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '${item.cantidadOfertas}',
                    style: TextStyle(
                      color: AppTheme.white,
                      fontSize: AppTheme.scaleText(context, 12),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),

          if (onRepublicar != null)
            Positioned(
              right: AppTheme.scale(context, AppTheme.spacing12),
              bottom: AppTheme.scale(context, AppTheme.spacing10),
              child: _CardActionChip(
                icon: LucideIcons.rotateCw,
                label: 'Volver a publicar',
                onTap: onRepublicar!,
              ),
            ),

          // El bloque de título es el único que navega -- la foto queda
          // libre para deslizar/hacer zoom. La píldora de acciones va justo
          // encima, con el mismo espacio que separa la píldora de la barra
          // de navegación en pide/oferta/paga/cobra/entrega/recibe.
          Positioned(
            left: AppTheme.scale(context, AppTheme.spacing12),
            right: AppTheme.scale(context, AppTheme.spacing12),
            bottom: AppTheme.scale(context, AppTheme.spacing10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onActualizar != null || onCancelar != null) ...[
                  Center(
                    child: IgIconsPill(
                      children: [
                        if (onActualizar != null)
                          IgIconButton(
                            icon: LucideIcons.fileEdit,
                            label: 'Actualizar',
                            color: AppTheme.black,
                            size: AppTheme.scale(context, AppTheme.icon20),
                            onTap: onActualizar,
                          ),
                        if (onCancelar != null)
                          IgIconButton(
                            icon: LucideIcons.xCircle,
                            label: 'Cancelar',
                            color: AppTheme.black,
                            size: AppTheme.scale(context, AppTheme.icon20),
                            onTap: onCancelar,
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
                ],
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing9),
                    vertical: AppTheme.scale(context, AppTheme.spacing6),
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.summaryCardBackground,
                    borderRadius: BorderRadius.circular(AppTheme.radius12),
                  ),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.titulo,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.white,
                            fontSize: AppTheme.scaleText(context, 12),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing2),
                        ),
                        Text(
                          pedidoDistintivo(id: item.id, titulo: item.titulo),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.white,
                            fontWeight: FontWeight.w700,
                            fontSize: AppTheme.scaleText(context, 12),
                          ),
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppTheme.scale(context, AppTheme.spacing9),
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.clock,
                                  size: AppTheme.icon13,
                                  color: AppTheme.white,
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing4,
                                  ),
                                ),
                                LiveTicker(
                                  builder: (context) => Text(
                                    _formatTimeAgo(item.createdAt),
                                    style: TextStyle(
                                      color: AppTheme.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: AppTheme.scaleText(context, 12),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            _buildOffersIndicator(context),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Pedidos anteriores a la multi-imagen solo traen la portada, así que se
  /// cae a `imagenId` cuando la lista viene vacía.
  List<String> get _fotos => item.imagenesIds.isNotEmpty
      ? item.imagenesIds
      : [if (item.imagenId != null) item.imagenId!];

  Widget _buildImage() {
    final fotos = _fotos;
    if (fotos.isEmpty) return Container(color: AppTheme.surfaceSubtle);
    // El bloque de título/fecha flota abajo -- los puntos necesitan más
    // separación que el default para no quedar debajo. Cuando además hay
    // píldora de acciones sobre ese bloque, hace falta aún más espacio.
    final hasAcciones = onActualizar != null || onCancelar != null;
    return ImageCarousel(
      imagenIds: fotos,
      fetch: controller.solicitudService.getRequestImageBytes,
      bottomInset: hasAcciones ? 135 : 90,
    );
  }

  Widget _buildOffersIndicator(BuildContext context) {
    if (item.estado == EstadoSolicitudEnum.aceptada ||
        item.estado == EstadoSolicitudEnum.cancelada ||
        item.estado == EstadoSolicitudEnum.expirada ||
        item.estado == EstadoSolicitudEnum.cerrado) {
      return const SizedBox.shrink();
    }

    if (item.cantidadOfertas > 0) {
      return Text(
        '${item.cantidadOfertas} ${item.cantidadOfertas == 1 ? 'oferta' : 'ofertas'}',
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w700,
          color: AppTheme.white,
        ),
      );
    }

    return Text(
      'Sin ofertas aún',
      style: TextStyle(
        fontSize: AppTheme.scaleText(context, 12),
        fontWeight: FontWeight.w700,
        color: AppTheme.white,
      ),
    );
  }

  String _formatTimeAgo(DateTime date) {
    final diff = DateTime.now().difference(date);
    if (diff.inDays > 30) return 'hace ${(diff.inDays / 30).floor()} meses';
    if (diff.inDays > 0) return 'hace ${diff.inDays} días';
    if (diff.inHours > 0) return 'hace ${diff.inHours} h';
    if (diff.inMinutes > 0) return 'hace ${diff.inMinutes} min';
    return 'Ahora';
  }
}

/// Acción sobre la foto del pedido: pastilla negra translúcida con texto
/// blanco, el mismo lenguaje de overlay del resto de la app.
class _CardActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _CardActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          // El alto de toque venía en ~28dp, por debajo del mínimo.
          constraints: BoxConstraints(
            minHeight: AppTheme.scale(context, AppTheme.minTouchTarget),
          ),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing9),
            vertical: AppTheme.scale(context, AppTheme.spacing6),
          ),
          decoration: BoxDecoration(
            color: AppTheme.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(AppTheme.radius12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: AppTheme.scale(context, AppTheme.icon14),
                color: AppTheme.white,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
              Text(
                label,
                style: AppTheme.captionStrong.copyWith(
                  color: AppTheme.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Badge de estado ───────────────────────────────────────────────────────────

class _StatusBadge extends StatelessWidget {
  final EstadoSolicitudEnum estado;
  const _StatusBadge({required this.estado});

  @override
  Widget build(BuildContext context) {
    Color color;
    String label;

    switch (estado) {
      case EstadoSolicitudEnum.activo:
        color = AppTheme.successColor;
        label = 'Activa';
        break;
      case EstadoSolicitudEnum.aceptada:
        color = AppTheme.primaryColor;
        label = 'Aceptada';
        break;
      case EstadoSolicitudEnum.cerrado:
        color = AppTheme.textSecondary;
        label = 'Cerrada';
        break;
      case EstadoSolicitudEnum.cancelada:
        color = AppTheme.errorColor;
        label = 'Cancelada';
        break;
      case EstadoSolicitudEnum.expirada:
        color = AppTheme.textSecondary;
        label = 'Expirada';
        break;
    }

    return _badge(label, color);
  }
}

class _TipoBadge extends StatelessWidget {
  final TipoSolicitudEnum tipo;
  const _TipoBadge({required this.tipo});

  @override
  Widget build(BuildContext context) {
    final label = tipo == TipoSolicitudEnum.producto
        ? 'Producto'
        : tipo == TipoSolicitudEnum.servicio
        ? 'Servicio'
        : 'Prod. + Serv.';

    return _badge(label, AppTheme.primaryColor);
  }
}

// Píldora sólida (no translúcida): viven sobre el scrim de una tarjeta-
// foto, así que necesitan contraste propio.
Widget _badge(String label, Color color) =>
    PhotoCardBadge(label: label, color: color);

// ── Skeleton de carga ─────────────────────────────────────────────────────────

class _SolicitudSkeleton extends StatefulWidget {
  const _SolicitudSkeleton();

  @override
  State<_SolicitudSkeleton> createState() => _SolicitudSkeletonState();
}

class _SolicitudSkeletonState extends State<_SolicitudSkeleton>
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
          itemCount: 5,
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
          Row(
            children: [
              _Bone(
                width: 52,
                height: AppTheme.scale(context, AppTheme.spacing20),
                radius: AppTheme.radius10,
                opacity: opacity,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
              _Bone(
                width: 60,
                height: AppTheme.scale(context, AppTheme.spacing20),
                radius: AppTheme.radius10,
                opacity: opacity,
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          _Bone(
            width: 160,
            height: AppTheme.scale(context, AppTheme.spacing15),
            radius: AppTheme.radius4,
            opacity: opacity,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          _Bone(
            width: double.infinity,
            height: AppTheme.scale(context, AppTheme.spacing12),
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
