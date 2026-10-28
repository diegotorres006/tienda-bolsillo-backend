import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/llamada_model.dart';
import 'package:tienda_bolsillo/screens/incoming_call_screen.dart';
import 'package:tienda_bolsillo/screens/update_required_screen.dart';
import 'package:tienda_bolsillo/service/cache_service.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/deep_link_service.dart';
import 'package:tienda_bolsillo/service/email_verification_link_signal.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/service/font_preference_service.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';
import 'package:tienda_bolsillo/service/nav_badge_signal.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/app/routes.dart';

bool _incomingScreenVisible = false;

/// Se completa cuando [_AuthGate] termina su navegación inicial; evita que
/// notificaciones en cold start naveguen encima (condición de carrera).
final Completer<void> _authGateSettled = Completer<void>();

void _signalAuthGateSettled() {
  if (!_authGateSettled.isCompleted) _authGateSettled.complete();
}

typedef AppBootstrapResult = ({
  Widget app,
  CallService callService,
  NotificationService notificationService,
  ChatService chatService,
});

/// Inicializa todos los servicios y retorna el widget raíz + referencias
/// para tareas post-frame. Se crean ANTES de [initializeNotificationFCMServices]
/// por si _onNotificationTap se dispara durante la init.
Future<AppBootstrapResult> buildApp() async {
  await CacheService.init();
  final fontPreferenceService = FontPreferenceService();
  await fontPreferenceService.load();
  final callService = CallService();
  final notificationService = NotificationService();
  final chatService = ChatService();
  final pedidosRefreshSignal = PedidosRefreshSignal();
  final ofertasRefreshSignal = OfertasRefreshSignal();
  final entregasRefreshSignal = EntregasRefreshSignal();
  final pagosRefreshSignal = PagosRefreshSignal();
  final chatRefreshSignal = ChatRefreshSignal();
  final navBadgeSignal = NavBadgeSignal();
  final shellNavigationSignal = ShellNavigationSignal();
  final emailVerificationLinkSignal = EmailVerificationLinkSignal();
  await navBadgeSignal.load();

  setCallServiceRef(callService);
  setNotificationServiceRef(notificationService);
  setChatServiceRef(chatService);
  setPedidosRefreshSignalRef(pedidosRefreshSignal);
  setOfertasRefreshSignalRef(ofertasRefreshSignal);
  setEntregasRefreshSignalRef(entregasRefreshSignal);
  setPagosRefreshSignalRef(pagosRefreshSignal);
  setChatRefreshSignalRef(chatRefreshSignal);
  setNavBadgeSignalRef(navBadgeSignal);
  setShellNavigationSignalRef(shellNavigationSignal);

  await initializeNotificationFCMServices();
  await DeepLinkService.init(emailVerificationLinkSignal);

  // Inyectar función de notificaciones locales del plugin ya inicializado
  chatService.setShowNotificationFn(showChatLocalNotification);

  // Un cambio de estado del pedido mueve varias pantallas a la vez; se
  // refresca todo de golpe para que ninguna quede desactualizada.
  chatService.setOnPedidoActualizado((evento) {
    ofertasRefreshSignal.notify();
    pagosRefreshSignal.notify();
    entregasRefreshSignal.notify();
    pedidosRefreshSignal.notify();
  });

  // La campana escucha su propio evento, no el de pedidos, porque dependía
  // solo del push y el push no llega si el dispositivo cambió de cuenta.
  chatService.setOnNotificacionNueva((evento) {
    notificationService.fetchUnreadCount();
    notificationService.fetchNotifications();
  });

  callService.addListener(() => _onCallStateChanged(callService));

  final app = MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: fontPreferenceService),
      ChangeNotifierProvider.value(value: callService),
      ChangeNotifierProvider.value(value: notificationService),
      ChangeNotifierProvider.value(value: chatService),
      ChangeNotifierProvider.value(value: pedidosRefreshSignal),
      ChangeNotifierProvider.value(value: ofertasRefreshSignal),
      ChangeNotifierProvider.value(value: entregasRefreshSignal),
      ChangeNotifierProvider.value(value: pagosRefreshSignal),
      ChangeNotifierProvider.value(value: chatRefreshSignal),
      ChangeNotifierProvider.value(value: navBadgeSignal),
      ChangeNotifierProvider.value(value: shellNavigationSignal),
      ChangeNotifierProvider.value(value: emailVerificationLinkSignal),
    ],
    child: const TiendaBolsilloApp(),
  );

  return (
    app: app,
    callService: callService,
    notificationService: notificationService,
    chatService: chatService,
  );
}

/// Programa tareas post-primer-frame: mensaje FCM que abrió la app desde
/// terminado, reintento de navegación pendiente y carga inicial de notificaciones.
void schedulePostFrameTasks({
  required CallService callService,
  required NotificationService notificationService,
  required ChatService chatService,
}) {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    // Mensaje FCM que causó la apertura desde estado terminado
    final message = await FirebaseMessaging.instance.getInitialMessage();
    final type = message?.data['type'] as String?;
    if (message != null) {
      if (type == 'CHAT_MESSAGE') {
        // El badge/estado de chat se actualiza ya; la navegación a la
        // conversación espera más abajo a que _AuthGate resuelva.
        chatService.handleChatPush(message.data);
      }
    }

    // Esperar a _AuthGate, siempre -- sin esto, `isAuthenticated` podía
    // leer `false` por una carrera, no por falta de sesión real.
    await _authGateSettled.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {},
    );

    if (message != null) {
      if (type == 'incoming_call') {
        // Se maneja recién acá: routeIncomingCall necesita el userId ya
        // restaurado, si no podía leer null y disparar un cambio falso.
        unawaited(routeIncomingCall(message.data));
      } else if (type != null && SessionService().isAuthenticated) {
        // Sin sesión activa no hay pantalla razonable a la que navegar
        // (quedaría encima del login intentando pedir datos sin token).
        navigateFromNotificationData(Map<String, dynamic>.from(message.data));
      }
    }

    // Cargar datos solo si la sesión ya está activa -- hacerlo sin sesión
    // genera 401s redundantes que compiten con el refresh de _AuthGate.
    if (SessionService().isAuthenticated) {
      notificationService.loadFilterPreference(
        defaultFilter: NotificationFilter.todas,
      );
      await notificationService.fetchReminderPreferences();
      notificationService.fetchNotifications();
      chatService.connect();
      chatService.fetchUnreadCount();
    }
  });
}

void _onCallStateChanged(CallService call) {
  if (call.state == CallState.ringing && !_incomingScreenVisible) {
    _incomingScreenVisible = true;
    navigatorKey.currentState
        ?.push(MaterialPageRoute(builder: (_) => const IncomingCallScreen()))
        .then((_) => _incomingScreenVisible = false);
  }

  if (call.state == CallState.active) {
    showOngoingCallNotification(call.callInfo?.remoteName ?? 'Llamada');
  }

  if (call.state == CallState.idle ||
      call.state == CallState.ended ||
      call.state == CallState.rejected ||
      call.state == CallState.timeout) {
    cancelOngoingCallNotification();
  }
}

class TiendaBolsilloApp extends StatelessWidget {
  const TiendaBolsilloApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Sin uso directo: solo suscribe este widget a los cambios de fuente
    // para que MaterialApp reconstruya el tema con la nueva tipografía.
    context.watch<FontPreferenceService>();
    return MaterialApp(
      title: 'tienda bolsillo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      navigatorKey: navigatorKey,
      onGenerateRoute: AppRoutes.onGenerateRoute,
      home: const _AuthGate(),
      locale: const Locale('es'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('es'), Locale('en')],
    );
  }
}

/// Pantalla inicial: verifica sesión persistida y redirige al home según
/// el rol, o muestra LoginScreen si no hay sesión.
class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    final session = SessionService();
    bool restored = await session.restoreSession();

    // Access token expirado pero hay refresh token: intentar renovar.
    if (!restored && session.refreshToken != null) {
      restored = await _tryRefreshSession(session);
      // Si el refresh falló (token revocado o expirado) limpiar la sesión
      // para no reintentar en cada apertura de la app.
      if (!restored) {
        await session.clearSession();
      }
    }

    if (!mounted) return;

    if (restored) {
      final token = session.accessToken;

      if (token != null && token.isNotEmpty) {
        try {
          final authService = AuthServiceFactory.create();
          final versionCheck = await authService.validateBackendVersion(token);

          if (!versionCheck.isCompatibleWithApp(
            ApiConfig.supportedBackendVersion,
          )) {
            await session.clearSession();
            if (!mounted) return;
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const UpdateRequiredScreen()),
            );
            _signalAuthGateSettled();
            return;
          }
        } catch (e) {
          debugPrint(
            'No se pudo validar version backend al restaurar sesion: $e',
          );
        }
      }

      // La app móvil es solo para clientes y negocios: una sesión guardada
      // de otro rol (p. ej. admin de una versión anterior) se revoca y vuelve
      // al login.
      if (!session.isClienteFinal && !session.isProveedor) {
        try {
          await AuthServiceFactory.create().logout();
        } catch (e) {
          debugPrint('No se pudo cerrar la sesión de un rol no soportado: $e');
          await session.clearSession();
        }
        if (!mounted) return;
        navigatorKey.currentState?.pushReplacementNamed(AppRoutes.login);
        _signalAuthGateSettled();
        return;
      }

      final restoredUserId = session.userId;
      if (restoredUserId != null) {
        unawaited(
          FcmRegistrationService.defaultInstance().ensureRegistered(
            restoredUserId,
          ),
        );
      }
      await session.loadClienteId();
      if (!mounted) return;

      final route = session.isClienteFinal
          ? AppRoutes.clienteShell
          : AppRoutes.providerLayout;
      navigatorKey.currentState?.pushReplacementNamed(route);
      _signalAuthGateSettled();
    } else {
      navigatorKey.currentState?.pushReplacementNamed(AppRoutes.login);
      _signalAuthGateSettled();
    }
  }

  /// Renueva la sesión usando el lock compartido de SessionService, para
  /// que un refresh concurrente de AuthenticatedHttpClient no duplique la llamada.
  Future<bool> _tryRefreshSession(SessionService session) async {
    try {
      return await session.performRefresh();
    } catch (e) {
      debugPrint('No se pudo renovar sesión al iniciar app: $e');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
