import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/delivery_tracker_controller.dart';
import 'package:tienda_bolsillo/controllers/pagos_tracker_controller.dart';
import 'package:tienda_bolsillo/controllers/solicitudes_tracker_controller.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/proveedor_model.dart';
import 'package:tienda_bolsillo/service/battery_optimization_service.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/service/identity_update_service.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_nav.dart';
import 'package:tienda_bolsillo/widgets/brand_app_bar.dart';
import 'package:tienda_bolsillo/widgets/nav_badge.dart';
import 'provider_home_screen.dart';
import 'solicitudes_proveedor_screen.dart';
import 'pagos_proveedor_screen.dart';
import 'entregas_screen.dart';
import 'proveedor_perfil_screen.dart';
import 'verificar_identidad_negocio_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ProviderLayout extends StatefulWidget {
  const ProviderLayout({super.key});

  @override
  State<ProviderLayout> createState() => _ProviderLayoutState();
}

class _ProviderLayoutState extends State<ProviderLayout>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  final DeliveryTrackerController _deliveryTracker =
      DeliveryTrackerController();
  final PagosTrackerController _pagosTracker = PagosTrackerController();
  final SolicitudesTrackerController _solicitudesTracker =
      SolicitudesTrackerController();

  final List<GlobalKey<NavigatorState>> _navKeys = List.generate(
    ProviderTab.count,
    (_) => GlobalKey<NavigatorState>(),
  );
  final List<int> _tabDepths = List.filled(ProviderTab.count, 0);
  late final List<_DepthObserver> _observers;

  final _proveedorService = ProveedorService();
  final _identityUpdateService = IdentityUpdateService();
  ProveedorResponse? _proveedor;
  Uint8List? _avatarBytes;
  // Proveedor.estado no distingue "N1 en revisión" de "N0 sin completar"
  // -- hay que consultar la solicitud PENDIENTE aparte para el banner.
  bool _tieneSolicitudPendiente = false;

  // Refresco inmediato de los trackers ante eventos FCM del otro lado —
  // antes solo se refrescaban con el poll de 2 minutos.
  late final PedidosRefreshSignal _pedidosRefreshSignal;
  late final PagosRefreshSignal _pagosRefreshSignal;
  late final EntregasRefreshSignal _entregasRefreshSignal;
  late final ChatRefreshSignal _chatRefreshSignal;

  // Permite que una pantalla fuera del Navigator de este tab pida saltar
  // al tab "Entrega" — ver ShellNavigationSignal.
  late final ShellNavigationSignal _shellNavigationSignal;

  // Red de seguridad ante pushes que no llegan a tiempo -- sin esto el
  // badge y el contenido de las tabs podían quedar desactualizados.
  Timer? _resumeSyncTimer;

  // Evita que un `resumed` falso (diálogo, cámara, OTP) o un tap de tab
  // justo después del timer generen un sync extra.
  DateTime? _lastSyncAt;
  static const _minSyncGap = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _observers = List.generate(
      ProviderTab.count,
      (i) => _DepthObserver(
        tabIndex: i,
        onDepthChanged: (tab, delta) => setState(
          () => _tabDepths[tab] = (_tabDepths[tab] + delta).clamp(0, 99),
        ),
      ),
    );
    _deliveryTracker.startTracking();
    _pagosTracker.startTracking();
    _solicitudesTracker.startTracking();

    _pedidosRefreshSignal = context.read<PedidosRefreshSignal>()
      ..addListener(_solicitudesTracker.refresh);
    _pagosRefreshSignal = context.read<PagosRefreshSignal>()
      ..addListener(_pagosTracker.refresh);
    _entregasRefreshSignal = context.read<EntregasRefreshSignal>()
      ..addListener(_deliveryTracker.refresh);
    _chatRefreshSignal = context.read<ChatRefreshSignal>();
    _shellNavigationSignal = context.read<ShellNavigationSignal>()
      ..addListener(_onTabRequested);
    // Arranque en frío desde una notificación: la solicitud se emitió
    // antes de que este shell existiera, así que se aplica ahora.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTabRequested());
    // Sin esto, el fabricante puede matar el isolate de background de FCM
    // o retrasar notificaciones/llamadas entrantes con la app cerrada (ver
    // BatteryOptimizationService). Se re-evalúa solo -- no molesta si ya
    // está concedida.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => BatteryOptimizationService.requestExemptionIfNeeded(context),
    );

    _resumeSyncTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _syncOnResume(),
    );

    // Autocurativo del token FCM, ahora también en el arranque en frío --
    // antes solo corría por el timer de 30s o al volver de background,
    // dejando hasta 30s (y Android puede pausar el timer en background,
    // así que en la práctica a veces más) sin revisar si el token vivo
    // cambió mientras la app estaba muerta. Cerrar sesión y volver a
    // entrar "arregla" las notificaciones precisamente porque eso es un
    // arranque en frío -- con esto, cualquier apertura normal ya alcanza.
    _ensureFcmRegistered();

    _loadProveedor();
  }

  void _ensureFcmRegistered() {
    final userId = SessionService().userId;
    if (userId != null) {
      FcmRegistrationService.defaultInstance().ensureRegistered(userId);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncOnResume();
  }

  /// Refresca badges y contenido de las 3 tabs y chats al reanudar, al
  /// cambiar de pestaña o cada 30s de respaldo, gateado por `_minSyncGap`.
  void _syncOnResume() {
    final now = DateTime.now();
    if (_lastSyncAt != null && now.difference(_lastSyncAt!) < _minSyncGap) {
      return;
    }
    _lastSyncAt = now;
    _pedidosRefreshSignal.notify();
    _pagosRefreshSignal.notify();
    _entregasRefreshSignal.notify();
    _chatRefreshSignal.notify();

    // La campana no tiene push en background (el isolate no puede tocar
    // NotificationService) -- sin este resync quedaba con el número viejo
    // hasta que el usuario entraba manualmente a la bandeja.
    context.read<NotificationService>().fetchUnreadCount();

    // Autocurativo: si Firebase rotó el token FCM mientras el proceso
    // estaba muerto (proveedor con la app mucho tiempo en background), acá
    // se detecta y se re-registra solo, sin depender de un logout/login.
    // Ver FcmRegistrationService.ensureRegistered.
    _ensureFcmRegistered();

    // Mismo motivo: si el fabricante revocó la excepción de batería
    // después de concedida (común en dispositivos que pasan mucho tiempo
    // en background), esto la vuelve a pedir -- respeta su propio cooldown
    // interno, no molesta en cada resync.
    if (mounted) BatteryOptimizationService.requestExemptionIfNeeded(context);
  }

  Future<void> _loadProveedor() async {
    try {
      final proveedor = await _proveedorService.getAuthenticatedProvider();
      if (!mounted) return;
      setState(() => _proveedor = proveedor);
      if (proveedor.fotoPerfilId != null) {
        final bytes = await _proveedorService.getImageBytes(
          proveedor.fotoPerfilId!,
        );
        if (mounted && bytes != null) {
          setState(() => _avatarBytes = bytes);
        }
      }
      if (proveedor.estado != EstadoProveedorEnum.activo) {
        final pendiente = await _identityUpdateService.getPendienteProveedor();
        if (mounted) {
          setState(() => _tieneSolicitudPendiente = pendiente != null);
        }
      } else if (_tieneSolicitudPendiente) {
        setState(() => _tieneSolicitudPendiente = false);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resumeSyncTimer?.cancel();
    _pedidosRefreshSignal.removeListener(_solicitudesTracker.refresh);
    _pagosRefreshSignal.removeListener(_pagosTracker.refresh);
    _entregasRefreshSignal.removeListener(_deliveryTracker.refresh);
    _shellNavigationSignal.removeListener(_onTabRequested);
    _deliveryTracker.dispose();
    _pagosTracker.dispose();
    _solicitudesTracker.dispose();
    _proveedorService.dispose();
    _identityUpdateService.dispose();
    super.dispose();
  }

  // Sync inmediato al cambiar de pestaña — no espera al poll de respaldo:
  // si el cliente confirmó en otra pestaña, debe reflejarse sin retraso.
  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    _syncOnResume();
  }

  void _onTabRequested() {
    final request = _shellNavigationSignal.pending;
    if (request == null || request.audience != ShellAudience.proveedor) return;
    _shellNavigationSignal.consume();

    if (request.tab != _selectedIndex) {
      setState(() => _selectedIndex = request.tab);
    }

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

  PreferredSizeWidget _buildBrandAppBar() {
    return BrandAppBar(
      avatarInitials: _proveedor?.inicial ?? 'P',
      avatarBytes: _avatarBytes,
      onAvatarTap: () async {
        await _navKeys[_selectedIndex].currentState?.push(
          MaterialPageRoute(builder: (_) => const ProveedorPerfilScreen()),
        );
        if (mounted) _loadProveedor();
      },
    );
  }

  Widget _buildNivelBanner() {
    final proveedor = _proveedor;
    if (proveedor == null || proveedor.estado == EstadoProveedorEnum.activo) {
      return const SizedBox.shrink();
    }

    final enRevision = _tieneSolicitudPendiente;

    return Material(
      color: AppTheme.infoBackground,
      child: InkWell(
        onTap: () async {
          await _navKeys[_selectedIndex].currentState?.push(
            MaterialPageRoute(
              builder: (_) =>
                  VerificarIdentidadNegocioScreen(proveedor: proveedor),
            ),
          );
          if (mounted) _loadProveedor();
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
                      ? 'Verificación del negocio en revisión'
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        final nav = _navKeys[_selectedIndex].currentState;
        if (nav != null && nav.canPop()) nav.pop();
      },
      child: Scaffold(
        appBar: _tabDepths[_selectedIndex] == 0 ? _buildBrandAppBar() : null,
        body: Column(
          children: [
            if (_selectedIndex == ProviderTab.home &&
                _tabDepths[_selectedIndex] == 0)
              _buildNivelBanner(),
            Expanded(
              child: IndexedStack(
                index: _selectedIndex,
                children: [
                  _buildTabNavigator(
                    ProviderTab.home,
                    const ProviderHomeScreen(),
                  ),
                  _buildTabNavigator(
                    ProviderTab.misOfertas,
                    const SolicitudesProveedorScreen(),
                  ),
                  _buildTabNavigator(
                    ProviderTab.cobros,
                    const PagosProveedorScreen(isEmbedded: true),
                  ),
                  _buildTabNavigator(
                    ProviderTab.entregas,
                    const EntregasScreen(screenTitle: 'Entrega'),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: Listenable.merge([
            _deliveryTracker,
            _pagosTracker,
            _solicitudesTracker,
          ]),
          builder: (context, _) => AppBottomNav(
            currentIndex: _selectedIndex,
            onTap: _onItemTapped,
            dark: true,
            items: [
              const BottomNavigationBarItem(
                icon: Icon(LucideIcons.house),
                activeIcon: Icon(LucideIcons.house),
                label: 'Inicio',
              ),
              BottomNavigationBarItem(
                icon: NavBadge(
                  // No suma acceptedCount: esa tab no muestra ofertas aceptadas.
                  icon: const Icon(LucideIcons.clipboardList),
                  count: _solicitudesTracker.pendingCount,
                ),
                activeIcon: NavBadge(
                  icon: const Icon(LucideIcons.clipboardList),
                  count: _solicitudesTracker.pendingCount,
                ),
                label: 'Oferta',
              ),
              BottomNavigationBarItem(
                icon: NavBadge(
                  icon: const Icon(LucideIcons.wallet),
                  count: _pagosTracker.pendingCount,
                ),
                activeIcon: NavBadge(
                  icon: const Icon(LucideIcons.wallet),
                  count: _pagosTracker.pendingCount,
                ),
                label: 'Cobra',
              ),
              BottomNavigationBarItem(
                icon: NavBadge(
                  icon: const Icon(LucideIcons.truck),
                  count: _deliveryTracker.pendingCount,
                ),
                activeIcon: NavBadge(
                  icon: const Icon(LucideIcons.truck),
                  count: _deliveryTracker.pendingCount,
                ),
                label: 'Entrega',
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
