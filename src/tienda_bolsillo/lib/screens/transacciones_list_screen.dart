import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'entrega_detalle_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class TransaccionesListScreen extends StatefulWidget {
  final int? clienteId;

  /// Estado al que queda fijo el listado — sin tabs para cambiarlo desde
  /// acá. La tab principal usa `null` (las 3 tabs, empezando en Pagada);
  /// el menú ⋮ ("Aceptados"/"Anulados") empuja esta misma pantalla con
  /// `validada`/`anulada`.
  final EstadoTransaccion? estadoFiltro;

  const TransaccionesListScreen({super.key, this.clienteId, this.estadoFiltro});

  @override
  State<TransaccionesListScreen> createState() =>
      _TransaccionesListScreenState();
}

const _tabsEstado = [
  (EstadoTransaccion.validada, 'Pagada', LucideIcons.checkCircle),
  (EstadoTransaccion.pendiente, 'Pendiente', LucideIcons.clock),
  (EstadoTransaccion.anulada, 'Anulada', LucideIcons.xCircle),
];

class _TransaccionesListScreenState extends State<TransaccionesListScreen> {
  final _service = TransaccionService();
  final _ofertaService = OfertaService();
  final _solicitudService = SolicitudService();
  final _proveedorService = ProveedorService();
  final _scrollController = ScrollController();

  int? _clienteId;

  // Datos crudos — se muestran de inmediato
  final List<TransaccionResponse> _items = [];

  // Enriquecimiento progresivo en background
  final Map<int, String> _distintivosOrdenes = {};
  final Map<int, String> _nombresProveedor = {};

  int _page = 1;
  int _totalPages = 1;
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  String? _errorMessage;

  late EstadoTransaccion _selectedEstado;

  // El cliente puede dejar esta lista abierta mientras el proveedor valida
  // o rechaza un comprobante (TRANSACTION_VALIDATED/TRANSACTION_REJECTED)
  // — sin esto, el estado de la transacción quedaba desactualizado hasta
  // un refresh manual.
  EntregasRefreshSignal? _entregasSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _selectedEstado = widget.estadoFiltro ?? _tabsEstado.first.$1;
    _scrollController.addListener(_onScroll);
    _init();
    _entregasSignal = context.read<EntregasRefreshSignal>()
      ..addListener(_onRemoteEvent);
  }

  void _onRemoteEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _loadFirst();
    });
  }

  @override
  void dispose() {
    _entregasSignal?.removeListener(_onRemoteEvent);
    _refreshDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _service.dispose();
    _ofertaService.dispose();
    _solicitudService.dispose();
    _proveedorService.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    var clienteId = widget.clienteId ?? SessionService().clienteId;
    if (clienteId == null) {
      await SessionService().loadClienteId();
      clienteId = widget.clienteId ?? SessionService().clienteId;
    }
    _clienteId = clienteId;
    _loadFirst();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) _loadMore();
  }

  Future<void> _loadFirst() async {
    if (_clienteId == null || _isLoading || _isRefreshing) return;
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
      final result = await _service.getTransaccionesByCliente(
        _clienteId!,
        page: 1,
        limit: 10,
        estado: _selectedEstado,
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
      final result = await _service.getTransaccionesByCliente(
        _clienteId!,
        page: nextPage,
        limit: 10,
        estado: _selectedEstado,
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
            setState(
              () => _distintivosOrdenes[tx.ordenId!] = 'Transacción #${tx.id}',
            );
          }
        }
      }
      if (!_nombresProveedor.containsKey(tx.proveedorId)) {
        try {
          final proveedor = await _proveedorService.getProviderById(
            tx.proveedorId,
          );
          final nombre =
              proveedor.nombreComercial ?? proveedor.razonSocial ?? 'Negocio';
          if (!mounted) return;
          setState(() => _nombresProveedor[tx.proveedorId] = nombre);
        } catch (_) {
          if (mounted) {
            setState(() => _nombresProveedor[tx.proveedorId] = 'Negocio');
          }
        }
      }
    }
  }

  void _applyEstado(EstadoTransaccion estado) {
    if (_selectedEstado == estado) return;
    setState(() => _selectedEstado = estado);
    _loadFirst();
  }

  void _navigateToDetail(int transaccionId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EntregaDetalleScreen(transaccionId: transaccionId),
      ),
    );
    _loadFirst();
  }

  String get _tituloAppBar => switch (widget.estadoFiltro) {
    EstadoTransaccion.validada => 'Aceptados',
    EstadoTransaccion.anulada => 'Anulados',
    _ => 'Historial de pagos',
  };

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: _tituloAppBar,
      actions: widget.estadoFiltro == null
          ? [
              AppFilterButton(
                active: _selectedEstado != _tabsEstado.first.$1,
                groups: [
                  AppFilterGroup(
                    options: [
                      for (final (estado, label, icon) in _tabsEstado)
                        AppFilterOption(
                          label: label,
                          icon: icon,
                          selected: _selectedEstado == estado,
                          onTap: () => _applyEstado(estado),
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
        child: _TransaccionSkeleton(),
      );
    }
    if (_errorMessage != null) return _buildErrorState();
    if (_items.isEmpty) return _buildEmptyState();

    return ColoredBox(
      color: AppTheme.surfaceSubtle,
      child: RefreshIndicator(
        color: AppTheme.primaryColor,
        onRefresh: _loadFirst,
        child: ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(
            vertical: AppTheme.scale(context, AppTheme.spacing8),
          ),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: _items.length + (_isLoadingMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == _items.length) return _buildLoadingMore();
            final tx = _items[index];
            return _TransaccionTile(
              tx: tx,
              titulo:
                  _distintivosOrdenes[tx.ordenId] ?? 'Transacción #${tx.id}',
              nombreProveedor: _nombresProveedor[tx.proveedorId] ?? 'Negocio',
              onTap: () => _navigateToDetail(tx.id),
            );
          },
        ),
      ),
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
              icon: LucideIcons.receiptText,
              title: 'Sin transacciones',
              subtitle: 'Desliza hacia abajo para actualizar',
              circleBackground: false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing18)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon48,
              color: AppTheme.primaryColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            Text(
              _errorMessage ?? 'Error al cargar transacciones',
              style: AppTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ElevatedButton.icon(
              onPressed: _loadFirst,
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

Color _colorEstadoTx(EstadoTransaccion e) => switch (e) {
  EstadoTransaccion.pendiente => AppTheme.warningColor,
  EstadoTransaccion.validada => AppTheme.secondaryColor,
  EstadoTransaccion.anulada => AppTheme.errorColor,
};

// Mismas etiquetas que las tabs de esta pantalla (Pagada/Pendiente/Anulada),
// en vez del label genérico de EstadoTransaccion (Validada/Anulada) que
// también usa el lado proveedor.
String _labelEstadoTx(EstadoTransaccion e) => switch (e) {
  EstadoTransaccion.pendiente => 'Pendiente',
  EstadoTransaccion.validada => 'Pagada',
  EstadoTransaccion.anulada => 'Anulada',
};

class _TransaccionTile extends StatelessWidget {
  final TransaccionResponse tx;
  final String titulo;
  final String nombreProveedor;
  final VoidCallback onTap;

  const _TransaccionTile({
    required this.tx,
    required this.titulo,
    required this.nombreProveedor,
    required this.onTap,
  });

  String _formatFecha(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw).toLocal();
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

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.borderRadius),
      child: Container(
        margin: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing12),
          vertical: AppTheme.scale(context, AppTheme.spacing5),
        ),
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing14)),
        decoration: BoxDecoration(
          color: AppTheme.white,
          borderRadius: BorderRadius.circular(AppTheme.borderRadius),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.shadowSmall,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    titulo,
                    style: AppTheme.titleSmall.copyWith(height: 1.2),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                Text(
                  _labelEstadoTx(tx.estado),
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    fontWeight: FontWeight.w700,
                    color: _colorEstadoTx(tx.estado),
                  ),
                ),
              ],
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing5)),

            Text(
              '\$${tx.montoTotal.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 14),
                fontWeight: FontWeight.w800,
                color: AppTheme.secondaryColor,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

            Row(
              children: [
                const Icon(
                  LucideIcons.store,
                  size: AppTheme.icon12,
                  color: AppTheme.textSecondary,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                Expanded(
                  child: Text(
                    nombreProveedor,
                    style: AppTheme.caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing3)),

            Row(
              children: [
                Icon(
                  LucideIcons.clock,
                  size: AppTheme.scale(context, 11),
                  color: AppTheme.textTertiary,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing3)),
                Text(
                  _formatFecha(tx.fechaPago),
                  style: AppTheme.captionStrong.copyWith(
                    color: AppTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TransaccionSkeleton extends StatefulWidget {
  const _TransaccionSkeleton();

  @override
  State<_TransaccionSkeleton> createState() => _TransaccionSkeletonState();
}

class _TransaccionSkeletonState extends State<_TransaccionSkeleton>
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
      begin: 0.06,
      end: 0.15,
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
        horizontal: AppTheme.scale(context, AppTheme.spacing12),
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing14)),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(AppTheme.borderRadius),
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
                  height: AppTheme.scale(context, AppTheme.spacing15),
                  radius: AppTheme.radius4,
                  opacity: o,
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              _Bone(
                width: 60,
                height: 11,
                radius: AppTheme.radius4,
                opacity: o,
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing7)),
          _Bone(
            width: 70,
            height: AppTheme.scale(context, AppTheme.spacing14),
            radius: AppTheme.radius4,
            opacity: o,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing7)),
          _Bone(
            width: double.infinity,
            height: 11,
            radius: AppTheme.radius4,
            opacity: o * 0.7,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          _Bone(
            width: 100,
            height: 11,
            radius: AppTheme.radius4,
            opacity: o * 0.5,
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
