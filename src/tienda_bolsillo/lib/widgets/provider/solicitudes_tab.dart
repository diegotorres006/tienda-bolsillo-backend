import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/screens/crear_oferta_screen.dart';
import 'package:tienda_bolsillo/screens/mis_ofertas_proveedor_screen.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/widgets/provider/pedido_por_confirmar_card.dart';
import 'package:tienda_bolsillo/widgets/responsive_photo_stack.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Tab "Mis ofertas" del proveedor — solo pedidos que "Requieren tu
/// respuesta". Las ofertas ya enviadas ("Esperando aceptación",
/// "Aceptadas") viven en `MisOfertasProveedorScreen`, accesible desde el
/// menú ⋮ de `SolicitudesProveedorScreen`.
class SolicitudesProveedorTab extends StatefulWidget {
  const SolicitudesProveedorTab({super.key});

  @override
  State<SolicitudesProveedorTab> createState() =>
      _SolicitudesProveedorTabState();
}

class _SolicitudesProveedorTabState extends State<SolicitudesProveedorTab>
    with AutomaticKeepAliveClientMixin {
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  List<SolicitudListItem> _solicitudes = [];
  int _currentPage = 1;
  int _totalPages = 1;
  static const int _pageSize = 10;

  final SolicitudService _solicitudService = SolicitudService();
  final OfertaService _ofertaService = OfertaService();

  // Pedidos que ya eligieron y esperan confirmación: van arriba de las
  // solicitudes disponibles porque tienen reloj corriendo.
  List<OfertaListItem> _porConfirmar = [];
  final Map<String, Uint8List> _ofertaImageCache = {};
  final Set<int> _procesandoOferta = {};
  final ClienteService _clienteService = ClienteService();
  final Map<int, String> _clienteNombres = {};

  final ScrollController _scrollController = ScrollController();

  PedidosRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadSolicitudes(refresh: true);
    _refreshSignal = context.read<PedidosRefreshSignal>();
    _refreshSignal!.addListener(_onPedidoEvent);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _solicitudService.dispose();
    _refreshSignal?.removeListener(_onPedidoEvent);
    _refreshDebounce?.cancel();
    super.dispose();
  }

  void _onPedidoEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final silent = _solicitudes.isNotEmpty || _porConfirmar.isNotEmpty;
      _loadSolicitudes(refresh: true, silent: silent);
    });
  }

  Future<void> _loadSolicitudes({
    bool refresh = false,
    bool silent = false,
  }) async {
    if (refresh) {
      if (_isLoading) return;
    } else {
      if (_isLoading || _isLoadingMore) return;
    }

    if (refresh) _currentPage = 1;

    if (!silent) {
      setState(() {
        if (refresh) {
          _isLoading = true;
          _solicitudes = [];
          _error = null;
        } else {
          _isLoadingMore = true;
        }
      });
    }

    try {
      final response = await _solicitudService.getAvailableRequests(
        page: _currentPage,
        limit: _pageSize,
        excludeMine: true,
        estado: 'ACTIVO',
        soloVigentes: true,
        orden: 'recientes',
      );
      if (!mounted) return;

      setState(() {
        if (refresh) {
          _solicitudes = response.items;
        } else {
          _solicitudes.addAll(response.items);
        }
        _totalPages = response.totalPages;
        _isLoading = false;
        _isLoadingMore = false;
      });

      if (refresh && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }

      unawaited(_loadClienteNombres(response.items));
      unawaited(_loadPorConfirmar(silent: silent));
    } on SolicitudException catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = 'Error inesperado. Intenta de nuevo.';
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  /// Un fallo acá no debe tumbar el tab: las solicitudes disponibles son
  /// el contenido principal.
  Future<void> _loadPorConfirmar({bool silent = false}) async {
    try {
      final response = await _ofertaService.getMyOffers(
        estado: EstadoOfertaEnum.reservada,
        limit: 20,
      );
      if (!mounted) return;
      setState(() => _porConfirmar = response.items);
      unawaited(_loadImagesForOfertas(response.items));
    } catch (_) {
      if (!mounted) return;
      if (silent) return;
      setState(() => _porConfirmar = []);
    }
  }

  Future<void> _loadImagesForOfertas(List<OfertaListItem> ofertas) async {
    for (final oferta in ofertas) {
      final imagenId = oferta.imagenId;
      if (imagenId == null || _ofertaImageCache.containsKey(imagenId)) continue;
      try {
        final bytes = await _ofertaService.getOfferImageBytes(imagenId);
        if (mounted) {
          setState(() => _ofertaImageCache[imagenId] = bytes);
        }
      } catch (_) {}
    }
  }

  Future<void> _onConfirmarPedido(OfertaListItem oferta) async {
    await _resolverPedido(
      oferta,
      accion: () => _ofertaService.confirmarPedido(oferta.id),
      exito: 'Pedido confirmado. El cliente ya puede pagar.',
    );
  }

  Future<void> _onRechazarPedido(OfertaListItem oferta) async {
    final confirmado = await AppDialog.warn(
      context,
      title: '¿No puedes atender este pedido?',
      message:
          'Tu oferta quedará cancelada y el cliente volverá a ver las otras '
          'ofertas de su pedido. Esta acción no se puede deshacer.',
      confirmLabel: 'No puedo atenderlo',
      cancelLabel: 'Volver',
    );
    if (!confirmado || !mounted) return;

    await _resolverPedido(
      oferta,
      accion: () => _ofertaService.rechazarPedido(oferta.id),
      exito: 'Avisamos al cliente que no puedes atenderlo.',
    );
  }

  /// Confirmar y rechazar comparten manejo de error: si el pedido ya no
  /// espera confirmación, solo cabe recargar y mostrar el estado real.
  Future<void> _resolverPedido(
    OfertaListItem oferta, {
    required Future<String> Function() accion,
    required String exito,
  }) async {
    setState(() => _procesandoOferta.add(oferta.id));
    try {
      await accion();
      if (!mounted) return;
      AppTheme.showSuccessToast(context, exito);
    } catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(
        context,
        e is OfertaException ? e.message : 'No se pudo completar la acción.',
      );
    } finally {
      if (mounted) {
        setState(() => _procesandoOferta.remove(oferta.id));
        await _loadPorConfirmar();
      }
    }
  }

  Future<void> _loadClienteNombres(List<SolicitudListItem> items) async {
    for (final item in items) {
      if (_clienteNombres.containsKey(item.id)) continue;
      try {
        // Si la API ya devuelve el nombre en la lista, usarlo directo
        if (item.clienteNombre != null) {
          if (mounted) {
            setState(() => _clienteNombres[item.id] = item.clienteNombre!);
          }
          continue;
        }
        // La API de lista no devuelve cliente_id → obtener solicitud completa
        int cid = item.clienteId ?? 0;
        if (cid == 0) {
          final solicitud = await _solicitudService.getRequestById(item.id);
          cid = solicitud.clienteId;
        }
        if (cid == 0) continue;
        final cliente = await _clienteService.getCustomerById(cid);
        if (mounted) {
          setState(() => _clienteNombres[item.id] = cliente.nombreCompleto);
        }
      } catch (_) {}
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) _loadMore();
  }

  void _loadMore() {
    if (_currentPage < _totalPages && !_isLoadingMore && !_isLoading) {
      _currentPage++;
      _loadSolicitudes();
    }
  }

  Future<void> _onRefresh() => _loadSolicitudes(refresh: true);

  Future<void> _onRechazar(SolicitudListItem item) async {
    final index = _solicitudes.indexOf(item);
    setState(() => _solicitudes.remove(item));
    try {
      await _solicitudService.descartarSolicitud(item.id);
      // Refresca el badge "Oferta" del bottom nav de inmediato, sin esperar
      // al poll de 2 min.
      _refreshSignal?.notify();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // Restaura el pedido en su posición original si el descarte falló.
        final restoreIndex = index.clamp(0, _solicitudes.length);
        _solicitudes.insert(restoreIndex, item);
      });
      AppTheme.showErrorToast(context, 'No se pudo descartar el pedido.');
    }
  }

  void _onOfertaEnviada(SolicitudListItem item) {
    setState(() => _solicitudes.remove(item));
    // Mismo motivo que en _onRechazar: refresca el badge "Oferta" ya.
    _refreshSignal?.notify();
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_isLoading) {
      return const ColoredBox(
        color: AppTheme.surfaceSubtle,
        child: _SolicitudProveedorSkeleton(),
      );
    }

    if (_error != null) return _buildErrorState();

    if (_solicitudes.isEmpty && _porConfirmar.isEmpty) {
      return _buildEmptyState();
    }

    return ColoredBox(color: AppTheme.surfaceSubtle, child: _buildList());
  }

  Widget _buildList() {
    return ResponsivePhotoStack(
      items: [
        for (final oferta in _porConfirmar)
          PedidoPorConfirmarCard(
            key: ValueKey('por-confirmar-${oferta.id}'),
            oferta: oferta,
            imageBytes: oferta.imagenId != null
                ? _ofertaImageCache[oferta.imagenId]
                : null,
            procesando: _procesandoOferta.contains(oferta.id),
            onConfirmar: () => _onConfirmarPedido(oferta),
            onRechazar: () => _onRechazarPedido(oferta),
          ),
        for (final item in _solicitudes)
          _SolicitudProveedorFullscreenCard(
            key: ValueKey('solicitud-${item.id}'),
            solicitud: item,
            clienteNombre: _clienteNombres[item.id],
            fetch: _solicitudService.getRequestImageBytes,
            onRechazar: () => _onRechazar(item),
            onOfertaEnviada: () => _onOfertaEnviada(item),
          ),
      ],
      onRefresh: _onRefresh,
      controller: _scrollController,
      footer: _isLoadingMore
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : null,
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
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
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: AppTheme.scaleText(context, 15),
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
            ElevatedButton.icon(
              onPressed: () => _loadSolicitudes(refresh: true),
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: AppTheme.primaryColor,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: AppTheme.emptyStateBoxHeight,
            child: const AppEmptyState(
              icon: LucideIcons.clipboardList,
              title: 'No hay pedidos disponibles',
              subtitle: 'Desliza hacia abajo para actualizar',
              circleBackground: false,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Tarjeta de solicitud sin oferta (tarjeta-foto) ────────────────────────────

class _SolicitudProveedorFullscreenCard extends StatelessWidget {
  final SolicitudListItem solicitud;
  final String? clienteNombre;
  final Future<Uint8List> Function(String id) fetch;
  final VoidCallback onRechazar;
  final VoidCallback onOfertaEnviada;

  const _SolicitudProveedorFullscreenCard({
    super.key,
    required this.solicitud,
    required this.onRechazar,
    required this.onOfertaEnviada,
    required this.fetch,
    this.clienteNombre,
  });

  /// Pedidos anteriores a la multi-imagen solo traen la portada, así que se
  /// cae a `imagenId` cuando la lista viene vacía.
  List<String> get _fotos {
    if (solicitud.imagenesIds.isNotEmpty) return solicitud.imagenesIds;
    final portada = solicitud.imagenId;
    return [if (portada != null) portada];
  }

  Future<void> _handleRechazar(BuildContext context) async {
    final confirmed = await AppDialog.warn(
      context,
      title: '¿Descartar pedido?',
      message:
          'Este pedido dejará de aparecer en tu lista. '
          'No podrás recuperarlo.',
      confirmLabel: 'Descartar',
      confirmColor: AppTheme.errorColor,
      icon: LucideIcons.trash2,
      iconColor: AppTheme.errorColor,
    );
    if (confirmed == true) onRechazar();
  }

  Future<void> _handleOfertar(BuildContext context) async {
    // rootNavigator: true — evita que el bottomNavigationBar del shell
    // del proveedor quede visible debajo de la pantalla de armar oferta.
    final result = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => CrearOfertaScreen(solicitudId: solicitud.id),
      ),
    );
    if (result == true) {
      if (context.mounted) {
        final tabSignal = context.read<ShellNavigationSignal>();
        AppTheme.showSuccessToast(
          context,
          'Oferta enviada. El cliente ya puede verla.',
        );
        // "Ver mi oferta" en la sheet de éxito solo cierra CrearOfertaScreen
        // -- sin esto, el proveedor volvía a este mismo feed de solicitudes
        // en vez de ver la oferta que acaba de enviar. ProviderTab.misOfertas
        // es la tab de este feed, no la pantalla "Mis ofertas": hay que
        // empujarla explícitamente dentro de esa tab.
        tabSignal.go(
          ShellAudience.proveedor,
          ProviderTab.misOfertas,
          screen: (_) => const MisOfertasProveedorScreen(),
        );
      }
      onOfertaEnviada();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildImage(),
          const IgnorePointer(child: _BottomScrim()),
          // Info del pedido agrupada arriba, acciones abajo (mismo criterio
          // que OfertaPendienteCard).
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
                    // Con nombre de cliente se muestra "X hizo este pedido";
                    // sin nombre (cargando o falló), solo el título.
                    clienteNombre != null
                        ? RichText(
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            text: TextSpan(
                              style: AppTheme.titleSmall.copyWith(
                                fontFamily: AppTheme.fontFamily,
                                color: AppTheme.white,
                                fontSize: AppTheme.scaleText(context, 12),
                              ),
                              children: [
                                TextSpan(text: clienteNombre),
                                const TextSpan(
                                  text: ' hizo este pedido:',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          )
                        : Text(
                            solicitud.titulo,
                            textAlign: TextAlign.center,
                            style: AppTheme.titleSmall.copyWith(
                              color: AppTheme.white,
                              fontSize: AppTheme.scaleText(context, 12),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    Text(
                      pedidoDistintivo(
                        id: solicitud.id,
                        titulo: solicitud.titulo,
                      ),
                      textAlign: TextAlign.center,
                      style: AppTheme.labelSmall.copyWith(
                        color: AppTheme.white,
                        fontWeight: FontWeight.w700,
                        fontSize: AppTheme.scaleText(context, 12),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    LiveTicker(
                      builder: (_) => Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Creado: ${_formatTimeAgo(solicitud.createdAt)}',
                            style: AppTheme.captionStrong.copyWith(
                              color: AppTheme.white,
                              fontWeight: FontWeight.w700,
                              fontSize: AppTheme.scaleText(context, 12),
                            ),
                          ),
                          if (solicitud.fechaExpiracion != null) ...[
                            Container(
                              width: 1,
                              height: AppTheme.scale(context, 10),
                              margin: EdgeInsets.symmetric(
                                horizontal: AppTheme.scale(
                                  context,
                                  AppTheme.spacing10,
                                ),
                              ),
                              color: AppTheme.white,
                            ),
                            Text(
                              'Expira en: '
                              '${_formatTimeRemaining(solicitud.fechaExpiracion!)}',
                              style: AppTheme.captionStrong.copyWith(
                                color: AppTheme.white,
                                fontWeight: FontWeight.w700,
                                fontSize: AppTheme.scaleText(context, 12),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Abajo: solo los íconos de acción, en su cápsula.
          Positioned(
            left: 0,
            right: 0,
            bottom: AppTheme.scale(context, AppTheme.spacing15),
            child: Center(child: _buildAccionesPill(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildAccionesPill(BuildContext context) {
    return IgIconsPill(
      children: [
        IgIconButton(
          icon: LucideIcons.x,
          label: 'Descartar',
          color: AppTheme.black,
          size: AppTheme.scale(context, AppTheme.icon20),
          onTap: () => _handleRechazar(context),
        ),
        IgIconButton(
          icon: LucideIcons.fileEdit,
          label: 'Ofertar',
          color: AppTheme.black,
          size: AppTheme.scale(context, AppTheme.icon20),
          onTap: () => _handleOfertar(context),
        ),
      ],
    );
  }

  Widget _buildImage() {
    final fotos = _fotos;
    if (fotos.isEmpty) return _imagePlaceholder();
    // bottomInset extra para que los puntos no queden debajo de la píldora
    // "Descartar/Ofertar".
    return ImageCarousel(imagenIds: fotos, fetch: fetch, bottomInset: 70);
  }

  Widget _imagePlaceholder() => Container(
    color: AppTheme.surfaceSubtle,
    child: const Center(
      child: Icon(
        LucideIcons.image,
        size: AppTheme.icon64,
        color: AppTheme.textTertiary,
      ),
    ),
  );

  String _formatTimeAgo(DateTime date) {
    final diff = DateTime.now().difference(date);
    if (diff.inDays > 30) return 'hace ${(diff.inDays / 30).floor()} meses';
    if (diff.inDays > 0) return 'hace ${diff.inDays} días';
    if (diff.inHours > 0) return 'hace ${diff.inHours} h';
    if (diff.inMinutes > 0) return 'hace ${diff.inMinutes} min';
    return 'Ahora';
  }

  String _formatTimeRemaining(DateTime fechaExpiracion) {
    final difference = fechaExpiracion.difference(DateTime.now());
    if (difference.isNegative) return 'Expirada';
    if (difference.inDays > 0) {
      return '${difference.inDays} ${difference.inDays == 1 ? 'día' : 'días'}';
    }
    if (difference.inHours > 0) {
      return '${difference.inHours} ${difference.inHours == 1 ? 'hora' : 'horas'}';
    }
    return '${difference.inMinutes} min';
  }
}

// ── Helper visual compartido por la tarjeta-foto ──────────────────────────────

class _BottomScrim extends StatelessWidget {
  const _BottomScrim();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(decoration: AppTheme.fullscreenCardScrim);
  }
}

// ── Skeleton de carga ─────────────────────────────────────────────────────────

class _SolicitudProveedorSkeleton extends StatefulWidget {
  const _SolicitudProveedorSkeleton();

  @override
  State<_SolicitudProveedorSkeleton> createState() =>
      _SolicitudProveedorSkeletonState();
}

class _SolicitudProveedorSkeletonState
    extends State<_SolicitudProveedorSkeleton>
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
      height: AppTheme.scale(context, 260),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
      decoration: BoxDecoration(
        color: AppTheme.textSecondary.withValues(alpha: opacity * 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _Bone(width: 180, height: 18, radius: 4, opacity: opacity),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          _Bone(
            width: double.infinity,
            height: 14,
            radius: 4,
            opacity: opacity * 0.7,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
          Row(
            children: [
              Expanded(
                child: _Bone(
                  width: double.infinity,
                  height: 36,
                  radius: 8,
                  opacity: opacity * 0.6,
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              Expanded(
                child: _Bone(
                  width: double.infinity,
                  height: 36,
                  radius: 8,
                  opacity: opacity * 0.6,
                ),
              ),
            ],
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
