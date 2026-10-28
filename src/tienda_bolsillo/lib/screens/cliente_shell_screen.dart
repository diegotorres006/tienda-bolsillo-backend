import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/cliente_model.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/entrega_list_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/battery_optimization_service.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/entrega_service.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/service/nav_badge_signal.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_nav.dart';
import 'package:tienda_bolsillo/widgets/brand_app_bar.dart';
import 'package:tienda_bolsillo/widgets/nav_badge.dart';
import 'package:tienda_bolsillo/screens/buscar_producto_screen.dart';
import 'package:tienda_bolsillo/screens/cliente_home_screen.dart';
import 'package:tienda_bolsillo/screens/cliente_perfil_screen.dart';
import 'package:tienda_bolsillo/screens/entregas_screen.dart';
import 'package:tienda_bolsillo/screens/ofertas_pendientes_screen.dart';
import 'package:tienda_bolsillo/screens/verify_identity_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ClienteShellScreen extends StatefulWidget {
  const ClienteShellScreen({super.key});

  @override
  State<ClienteShellScreen> createState() => _ClienteShellScreenState();
}

class _ClienteShellScreenState extends State<ClienteShellScreen>
    with WidgetsBindingObserver {
  int _selectedTab = ClienteTab.inicio;

  final List<GlobalKey<NavigatorState>> _navKeys = List.generate(
    ClienteTab.count,
    (_) => GlobalKey<NavigatorState>(),
  );
  final List<int> _tabDepths = List.filled(ClienteTab.count, 0);
  late final List<_DepthObserver> _observers;

  // Señal para que un acceso rápido del Home preseleccione la categoría en
  // "Pídelo" (no se recrea al cambiar de tab, así que no basta un parámetro).
  final ValueNotifier<int?> _categoriaSignal = ValueNotifier(null);

  final _clienteService = ClienteService();
  final _solicitudService = SolicitudService();
  final _entregaService = EntregaService();
  ClientePublicResponse? _cliente;
  Uint8List? _avatarBytes;

  // Red de seguridad ante pushes que no llegan o se enrutan al isolate de
  // background -- sin esto el badge solo se reconciliaría al reanudar.
  Timer? _reconcileTimer;

  // Igual que en ProviderLayout: evita que un `resumed` falso (diálogo,
  // cámara, OTP) dispare otra ronda de paginación, y evita solapes.
  DateTime? _lastReconcileAt;
  bool _reconciling = false;
  static const _minReconcileGap = Duration(seconds: 30);

  // Recibe los saltos de tab pedidos desde fuera de este State — hoy solo
  // las notificaciones, que antes empujaban sobre el Navigator raíz.
  late final ShellNavigationSignal _shellNavigationSignal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shellNavigationSignal = context.read<ShellNavigationSignal>()
      ..addListener(_onShellNavigationRequested);
    // Arranque en frío desde una notificación: la solicitud se emitió
    // antes de que este shell existiera, así que se aplica ahora.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onShellNavigationRequested(),
    );
    // Sin esto, el fabricante puede matar el isolate de background de FCM
    // o retrasar notificaciones/llamadas entrantes con la app cerrada (ver
    // BatteryOptimizationService). Se re-evalúa solo -- no molesta si ya
    // está concedida.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => BatteryOptimizationService.requestExemptionIfNeeded(context),
    );
    _observers = List.generate(
      ClienteTab.count,
      (i) => _DepthObserver(
        tabIndex: i,
        onDepthChanged: (tab, delta) => setState(
          () => _tabDepths[tab] = (_tabDepths[tab] + delta).clamp(0, 99),
        ),
      ),
    );
    _loadCliente();
    _reconcileNavBadges();
    _reconcileTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _reconcileNavBadges(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconcileTimer?.cancel();
    _shellNavigationSignal.removeListener(_onShellNavigationRequested);
    _categoriaSignal.dispose();
    _clienteService.dispose();
    _solicitudService.dispose();
    _entregaService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reconcileNavBadges();
  }

  /// Reconcilia el badge de "Pago"/"Entrega" contra el backend al abrir o
  /// reanudar, para el caso en que la actualización llegó por FCM sin foreground.
  Future<void> _reconcileNavBadges() async {
    if (_reconciling) return;
    final now = DateTime.now();
    if (_lastReconcileAt != null &&
        now.difference(_lastReconcileAt!) < _minReconcileGap) {
      return;
    }
    _reconciling = true;
    _lastReconcileAt = now;
    try {
      await _doReconcileNavBadges();
    } finally {
      _reconciling = false;
    }

    // Autocurativo: si Firebase rotó el token FCM mientras el proceso
    // estaba muerto, acá se detecta y se re-registra solo, sin depender de
    // un logout/login. Ver FcmRegistrationService.ensureRegistered.
    final userId = SessionService().userId;
    if (userId != null) {
      FcmRegistrationService.defaultInstance().ensureRegistered(userId);
    }

    // el fabricante revocó la excepción de batería
    // después de concedida, esto la vuelve a pedir -- respeta su propio
    // cooldown interno, no molesta en cada resync.
    if (mounted) BatteryOptimizationService.requestExemptionIfNeeded(context);
  }

  Future<void> _doReconcileNavBadges() async {
    final navBadge = context.read<NavBadgeSignal>();

    try {
      const pageSize = 50;
      final allSolicitudes = <SolicitudListItem>[];
      var page = 1;
      while (true) {
        final resp = await _solicitudService.getMyRequests(
          estados: [EstadoSolicitudEnum.activo.value],
          page: page,
          limit: pageSize,
        );
        allSolicitudes.addAll(resp.items);
        if (page >= resp.totalPages) break;
        page++;
      }

      final conOfertas = allSolicitudes.where((s) => s.cantidadOfertas > 0);
      final futures = conOfertas.map(
        (s) => _fetchAllOfertaKeys(
          s.id,
        ).catchError((_) => <({int solicitudId, int ofertaId})>[]),
      );
      final ofertas = (await Future.wait(futures)).expand((e) => e).toList();
      await navBadge.reconcileOfertas(ofertas);
    } catch (_) {}

    try {
      const pageSize = 20;
      final allEntregas = <EntregaListItem>[];
      var page = 1;
      while (true) {
        final entregasResp = await _entregaService.getMisEntregas(
          actor: EntregaActor.cliente,
          page: page,
          limit: pageSize,
          soloActivas: true,
        );
        allEntregas.addAll(entregasResp.items);
        if (page >= entregasResp.totalPages) break;
        page++;
      }
      await navBadge.reconcileEntregas(
        allEntregas
            .where(_entregaRequiereAccionCliente)
            .map(
              (e) => (
                transaccionId: e.transaccionId,
                state:
                    '${e.payment.estado.value}|'
                    '${e.delivery.estadoEntrega.toDatabaseValue}',
              ),
            )
            .toList(),
      );
    } catch (_) {}

    // La reconciliación de arriba solo actualiza el contador del badge.
    // Sin esto, las tabs embebidas quedan con datos viejos hasta un refresh manual.
    if (!mounted) return;
    context.read<OfertasRefreshSignal>().notify();
    context.read<EntregasRefreshSignal>().notify();
    context.read<ChatRefreshSignal>().notify();

    // La campana no tiene push en background (el isolate no puede tocar
    // NotificationService) -- sin este resync quedaba con el número viejo
    // hasta que el usuario entraba manualmente a la bandeja.
    context.read<NotificationService>().fetchUnreadCount();
  }

  /// El badge de "Recibe" solo cuenta entregas que de verdad le piden algo
  /// al cliente: confirmar recepción o reenviar comprobante anulado.
  bool _entregaRequiereAccionCliente(EntregaListItem e) {
    if (e.payment.estado == EstadoTransaccion.anulada) return true;
    return e.payment.estado == EstadoTransaccion.validada &&
        (e.delivery.estadoEntrega == DeliveryStatus.readyForPickup ||
            e.delivery.estadoEntrega == DeliveryStatus.inTransit);
  }

  /// Trae todas las páginas de ofertas de [solicitudId], no solo la
  /// primera, para no perder ofertas no vistas en la reconciliación.
  Future<List<({int solicitudId, int ofertaId})>> _fetchAllOfertaKeys(
    int solicitudId,
  ) async {
    const pageSize = 20;
    final keys = <({int solicitudId, int ofertaId})>[];
    var page = 1;
    while (true) {
      final resp = await _solicitudService.getRequestOffers(
        solicitudId,
        page: page,
        limit: pageSize,
      );
      keys.addAll(
        resp.items.map((o) => (solicitudId: solicitudId, ofertaId: o.id)),
      );
      if (page >= resp.totalPages) break;
      page++;
    }
    return keys;
  }

  void _setTab(int index) {
    if (_selectedTab != index) setState(() => _selectedTab = index);
  }

  void _onShellNavigationRequested() {
    final request = _shellNavigationSignal.pending;
    if (request == null || request.audience != ShellAudience.cliente) return;
    _shellNavigationSignal.consume();

    _setTab(request.tab);

    final screen = request.screen;
    if (screen == null) {
      // Sin pantalla de detalle el destino es la raíz de la tab: se descarta
      // lo apilado para que ambos caminos terminen en el mismo lugar.
      _navKeys[request.tab].currentState?.popUntil((r) => r.isFirst);
      return;
    }

    // Tras el frame: si la tab acaba de cambiar, su Navigator todavía no
    // terminó de montarse y `currentState` sería null.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _navKeys[request.tab].currentState;
      if (navigator == null) return;
      navigator.popUntil((r) => r.isFirst);
      navigator.push(MaterialPageRoute(builder: screen));
    });
  }

  Future<void> _loadCliente() async {
    try {
      final cliente = await _clienteService.getAuthenticatedCustomer();
      if (!mounted) return;
      SessionService().setClienteNivel(cliente.nivelRegistro);
      setState(() => _cliente = cliente);
      if (cliente.fotoPerfilId != null) {
        final bytes = await _clienteService.getImageBytes(
          cliente.fotoPerfilId!,
        );
        if (mounted && bytes != null) {
          setState(() => _avatarBytes = bytes);
        }
      }
    } catch (_) {}
  }

  Widget _buildTabNavigator(int index, Widget initialPage) {
    return Navigator(
      key: _navKeys[index],
      observers: [_observers[index]],
      onGenerateRoute: (settings) {
        if (settings.name == Navigator.defaultRouteName) {
          return MaterialPageRoute(builder: (_) => initialPage);
        }
        return AppRoutes.onGenerateRoute(settings);
      },
    );
  }

  void _onSelectCategoria(int categoriaId) {
    _categoriaSignal.value = categoriaId;
    _setTab(ClienteTab.pide);
  }

  PreferredSizeWidget _buildBuscarAppBar() {
    return BrandAppBar(
      avatarInitials: _cliente?.iniciales ?? 'C',
      avatarBytes: _avatarBytes,
      onAvatarTap: () async {
        await _navKeys[_selectedTab].currentState?.push(
          MaterialPageRoute(builder: (_) => const ClientePerfilScreen()),
        );
        if (mounted) _loadCliente();
      },
    );
  }

  Widget _buildNivelBanner() {
    final cliente = _cliente;
    if (cliente == null || cliente.puedeOperar) return const SizedBox.shrink();

    final enRevision =
        cliente.nivelRegistro == NivelRegistroClienteEnum.n1Pendiente;

    return Material(
      color: AppTheme.infoBackground,
      child: InkWell(
        onTap: () async {
          await _navKeys[_selectedTab].currentState?.push(
            MaterialPageRoute(
              builder: (_) => VerificarIdentidadScreen(cliente: cliente),
            ),
          );
          if (mounted) _loadCliente();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing16),
            vertical: AppTheme.scale(context, AppTheme.spacing10),
          ),
          child: Row(
            children: [
              Icon(
                enRevision ? LucideIcons.hourglass : LucideIcons.shieldAlert,
                color: AppTheme.infoColor,
                size: AppTheme.icon18,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
              Expanded(
                child: Text(
                  enRevision
                      ? 'Verificación en revisión'
                      : 'Pulsa aquí para completar tu registro',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 10),
                    fontWeight: FontWeight.w600,
                    color: AppTheme.infoColor,
                  ),
                ),
              ),
              if (!enRevision)
                Icon(
                  LucideIcons.chevronRight,
                  color: AppTheme.infoColor,
                  size: AppTheme.icon18,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        final nav = _navKeys[_selectedTab].currentState;
        if (nav != null && nav.canPop()) nav.pop();
      },
      child: Scaffold(
        appBar: _tabDepths[_selectedTab] == 0 ? _buildBuscarAppBar() : null,
        body: Column(
          children: [
            if (_selectedTab == ClienteTab.inicio &&
                _tabDepths[_selectedTab] == 0)
              _buildNivelBanner(),
            Expanded(
              child: IndexedStack(
                index: _selectedTab,
                children: [
                  _buildTabNavigator(
                    ClienteTab.inicio,
                    ClienteHomeScreen(onSelectCategoria: _onSelectCategoria),
                  ),
                  _buildTabNavigator(
                    ClienteTab.pide,
                    BuscarProductoScreen(
                      isEmbedded: true,
                      categoriaSignal: _categoriaSignal,
                    ),
                  ),
                  _buildTabNavigator(
                    ClienteTab.paga,
                    const OfertasPendientesScreen(isEmbedded: true),
                  ),
                  _buildTabNavigator(
                    ClienteTab.recibe,
                    const EntregasScreen(screenTitle: 'Recibe'),
                  ),
                ],
              ),
            ),
          ],
        ),

        // para toda la navegación inferior del cliente).
        bottomNavigationBar: Consumer<NavBadgeSignal>(
          builder: (context, navBadge, _) => AppBottomNav(
            currentIndex: _selectedTab,
            onTap: _setTab,
            dark: true,
            items: [
              const BottomNavigationBarItem(
                icon: Icon(LucideIcons.house),
                activeIcon: Icon(LucideIcons.house),
                label: 'Inicio',
              ),
              BottomNavigationBarItem(
                icon: NavBadge(
                  icon: const Icon(LucideIcons.shoppingCart),
                  count: navBadge.pedidosPendingCount,
                ),
                activeIcon: NavBadge(
                  icon: const Icon(LucideIcons.shoppingCart),
                  count: navBadge.pedidosPendingCount,
                ),
                label: 'Pide',
              ),
              BottomNavigationBarItem(
                icon: NavBadge(
                  icon: const Icon(LucideIcons.creditCard),
                  count: navBadge.ofertasPendingCount,
                ),
                activeIcon: NavBadge(
                  icon: const Icon(LucideIcons.creditCard),
                  count: navBadge.ofertasPendingCount,
                ),
                label: 'Paga',
              ),
              BottomNavigationBarItem(
                icon: NavBadge(
                  icon: const Icon(LucideIcons.truck),
                  count: navBadge.entregasPendingCount,
                ),
                activeIcon: NavBadge(
                  icon: const Icon(LucideIcons.truck),
                  count: navBadge.entregasPendingCount,
                ),
                label: 'Recibe',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DepthObserver extends NavigatorObserver {
  final int tabIndex;
  final void Function(int tab, int delta) onDepthChanged;

  _DepthObserver({required this.tabIndex, required this.onDepthChanged});

  @override
  void didPush(Route route, Route? previousRoute) {
    // Skip the initial route push (previousRoute is null)
    if (previousRoute != null) onDepthChanged(tabIndex, 1);
  }

  @override
  void didPop(Route route, Route? previousRoute) =>
      onDepthChanged(tabIndex, -1);

  @override
  void didRemove(Route route, Route? previousRoute) =>
      onDepthChanged(tabIndex, -1);

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {}
}
