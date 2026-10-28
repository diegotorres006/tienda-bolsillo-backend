import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/saved_account.dart';
import 'package:tienda_bolsillo/service/app_badge_service.dart';
import 'package:tienda_bolsillo/core/session/saved_accounts_service.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/service/fcm/notification_delivery_trace_service.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/entrega_detalle_seed.dart';
import 'package:tienda_bolsillo/models/llamada_model.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/screens/active_call_screen.dart';
import 'package:tienda_bolsillo/screens/calificacion_screen.dart';
import 'package:tienda_bolsillo/screens/chat_list_screen.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/screens/edit_customer_profile_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/screens/request_detail_screen.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/nav_badge_signal.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';

final FlutterLocalNotificationsPlugin _localPlugin =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationDetails _callChannel = AndroidNotificationDetails(
  'incoming_calls_v2',
  'Llamadas entrantes',
  channelDescription: 'Llamadas con acciones de contestar y colgar',
  importance: Importance.max,
  priority: Priority.max,
  fullScreenIntent: true,
  category: AndroidNotificationCategory.call,
  ticker: 'Llamada entrante',
  playSound: true,
  sound: UriAndroidNotificationSound('content://settings/system/ringtone'),
  enableVibration: true,
  actions: [
    AndroidNotificationAction(
      'answer_call',
      'Contestar',
      showsUserInterface: true,
      cancelNotification: true,
    ),
  ],
);

/// Canal para llamada entrante en foreground: sin sonido/banner (Importance.low)
/// para no solaparse con IncomingCallScreen, solo visible en la bandeja.
const AndroidNotificationDetails _callChannelForeground =
    AndroidNotificationDetails(
      'incoming_calls_foreground',
      'Llamada entrante (bandeja)',
      channelDescription: 'Estado de llamada entrante sin sonido ni banner',
      importance: Importance.low,
      priority: Priority.low,
      showWhen: false,
      category: AndroidNotificationCategory.call,
      actions: [
        AndroidNotificationAction(
          'answer_call',
          'Contestar',
          showsUserInterface: true,
          cancelNotification: true,
        ),
      ],
    );

/// Sufijo _v2: los canales de Android son inmutables una vez creados, así
/// que cambiar el sonido exige un ID nuevo.
const AndroidNotificationDetails _chatChannel = AndroidNotificationDetails(
  'chat_channel_v2',
  'Chat',
  channelDescription: 'Mensajes de chat en tiempo real',
  importance: Importance.high,
  priority: Priority.high,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('timbre_tienda'),
);

const AndroidNotificationDetails _defaultChannel = AndroidNotificationDetails(
  'default_v2',
  'Notificaciones',
  channelDescription: 'Canal por defecto',
  importance: Importance.high,
  priority: Priority.high,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('timbre_tienda'),
);

/// Canal de ofertas y pedidos (NEW_OFFER, OFFER_UPDATED, NEW_REQUEST,
/// REQUEST_UPDATED, OFFER_ACCEPTED) con botón "Ver oferta". También cubre
/// pago/cobro/entrega/recibe (TRANSACTION_*, NEW_PAYMENT_VOUCHER,
/// NEW_LOCAL_PAYMENT_ORDER, ORDER_CONFIRMED, PAYMENT_SUBMITTED, DELIVERY_*)
/// -- antes tenían su propio canal/sonido (pagos_entregas), pero se
/// consolidó todo al mismo timbre.
const AndroidNotificationDetails _offerChannel = AndroidNotificationDetails(
  'offers_v2',
  'Ofertas',
  channelDescription: 'Notificaciones de nuevas ofertas',
  importance: Importance.high,
  priority: Priority.high,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('timbre_tienda'),
  actions: [
    AndroidNotificationAction(
      'view_offer',
      'Ver oferta',
      showsUserInterface: true,
      cancelNotification: true,
    ),
  ],
);

// ID fijo para la notificación de llamada entrante (cancelable desde código)
const int _kIncomingCallNotifId = 9000;
// ID fijo para la notificación persistente de llamada activa
const int _kOngoingCallNotifId = 9001;

Future<void> showOngoingCallNotification(String callerName) async {
  final details = AndroidNotificationDetails(
    'ongoing_call',
    'Llamada en progreso',
    channelDescription: 'Muestra el estado de la llamada activa',
    importance: Importance.low,
    priority: Priority.low,
    ongoing: true,
    autoCancel: false,
    showWhen: false,
    colorized: true,
    color: AppTheme.successColor,
    category: AndroidNotificationCategory.call,
    largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
    actions: const [
      AndroidNotificationAction(
        'return_to_call',
        'Volver a la llamada',
        showsUserInterface: true,
        cancelNotification: false,
      ),
      AndroidNotificationAction(
        'end_call',
        'Colgar',
        showsUserInterface: true,
        cancelNotification: true,
      ),
    ],
  );
  await _localPlugin.show(
    _kOngoingCallNotifId,
    'En llamada con $callerName',
    'Toca para regresar a la llamada',
    NotificationDetails(android: details),
    payload: 'ongoing_call',
  );
}

Future<void> cancelOngoingCallNotification() async {
  await _localPlugin.cancel(_kOngoingCallNotifId);
}

Future<void> cancelIncomingCallNotification() async {
  await _localPlugin.cancel(_kIncomingCallNotifId);
}

// Ventana corta de dedup (TICKET-12): con la app en foreground y WS
// conectado, el mismo mensaje puede llegar casi al mismo tiempo por WS y
// por FCM -- sin esto, el usuario ve el banner duplicado. Es una red de
// seguridad del lado cliente; la deduplicación real vive en el backend
// (ver RealtimeEventHandler/PushNotificationEventHandler). No reemplaza
// esa lógica, solo cubre el caso borde de ambos canales entregando en
// foreground casi simultáneamente.
const _dedupWindow = Duration(seconds: 8);
final Map<String, DateTime> _recentlyShownDedupKeys = {};

/// True si `dedupKey` ya se mostró dentro de la ventana -- y lo registra
/// si no. `null` nunca se considera duplicado (falla abierto: mejor
/// mostrar de más que perder un aviso real).
bool _isDuplicateNotification(String? dedupKey) {
  if (dedupKey == null) return false;
  final now = DateTime.now();
  _recentlyShownDedupKeys.removeWhere(
    (_, seenAt) => now.difference(seenAt) > _dedupWindow,
  );
  if (_recentlyShownDedupKeys.containsKey(dedupKey)) return true;
  _recentlyShownDedupKeys[dedupKey] = now;
  return false;
}

/// Muestra una notificación local de chat usando el plugin ya inicializado.
/// Llamar desde ChatService para evitar múltiples instancias del plugin.
///
/// Punto único compartido por los dos transportes de un mensaje de chat que
/// llega con la app abierta: FCM en foreground ([handleChatPush]) y el
/// evento `chat_notification` del WS de chat. Por eso también alimenta la
/// campana de notificaciones generales acá — antes solo mostraba el banner
/// del sistema y la campana nunca se enteraba de un mensaje nuevo.
Future<void> showChatLocalNotification({
  required String title,
  required String body,
  int? conversacionId,
  String? dedupKey,
}) async {
  if (_isDuplicateNotification(dedupKey)) {
    debugPrint('[Notif] duplicado suprimido dedupKey=$dedupKey');
    return;
  }
  final payload =
      'type=CHAT_MESSAGE'
      '${conversacionId != null ? '&conversacion_id=$conversacionId' : ''}';
  await _localPlugin.show(
    conversacionId ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
    title,
    body,
    const NotificationDetails(android: _chatChannel),
    payload: payload,
  );
  _notificationServiceRef?.addLocalNotification(
    title: title,
    body: body,
    type: 'CHAT_MESSAGE',
    data: {
      'type': 'CHAT_MESSAGE',
      if (conversacionId != null) 'conversacion_id': conversacionId.toString(),
    },
  );
}

// Referencias a los servicios globales (inyectadas desde app_bootstrap.dart)
CallService? _callServiceRef;
NotificationService? _notificationServiceRef;
ChatService? _chatServiceRef;
PedidosRefreshSignal? _pedidosRefreshSignalRef;
OfertasRefreshSignal? _ofertasRefreshSignalRef;
EntregasRefreshSignal? _entregasRefreshSignalRef;
PagosRefreshSignal? _pagosRefreshSignalRef;
ChatRefreshSignal? _chatRefreshSignalRef;
NavBadgeSignal? _navBadgeSignalRef;
ShellNavigationSignal? _shellNavigationSignalRef;

/// Navega a [ActiveCallScreen].
/// Si ya está montada (el usuario está viéndola), no hace nada.
/// Si no, la pushea una sola vez.
void goToActiveCallScreen() {
  if (_callServiceRef?.activeScreenOpen == true) return;
  navigatorKey.currentState?.push(
    MaterialPageRoute(
      settings: const RouteSettings(name: ActiveCallScreen.routeName),
      builder: (_) => const ActiveCallScreen(),
    ),
  );
}

void setCallServiceRef(CallService service) => _callServiceRef = service;
void setNotificationServiceRef(NotificationService service) =>
    _notificationServiceRef = service;
void setChatServiceRef(ChatService service) => _chatServiceRef = service;
void setPedidosRefreshSignalRef(PedidosRefreshSignal signal) =>
    _pedidosRefreshSignalRef = signal;
void setOfertasRefreshSignalRef(OfertasRefreshSignal signal) =>
    _ofertasRefreshSignalRef = signal;
void setEntregasRefreshSignalRef(EntregasRefreshSignal signal) =>
    _entregasRefreshSignalRef = signal;
void setPagosRefreshSignalRef(PagosRefreshSignal signal) =>
    _pagosRefreshSignalRef = signal;
void setChatRefreshSignalRef(ChatRefreshSignal signal) =>
    _chatRefreshSignalRef = signal;
void setNavBadgeSignalRef(NavBadgeSignal signal) => _navBadgeSignalRef = signal;
void setShellNavigationSignalRef(ShellNavigationSignal signal) =>
    _shellNavigationSignalRef = signal;

/// Un mismo dispositivo físico puede tener varias cuentas guardadas
/// (selector "cambiar de cuenta"), y todas pueden recibir llamadas ahí --
/// el token FCM ya no se libera de una cuenta al registrar otra (ver
/// FireCloudMessagingService.register_device en el backend). Este es el
/// punto único de entrada para cualquier payload `incoming_call`, sin
/// importar el canal por el que llegó (foreground, tap en background,
/// cold start, botón "Contestar"): decide si la llamada es para la cuenta
/// activa, para otra cuenta guardada aquí, o para una cuenta que no está
/// guardada en este dispositivo.
///
/// Punto único de entrada para un payload FCM `incoming_call`.
Future<void> routeIncomingCall(
  Map<String, dynamic> data, {
  bool autoAccept = false,
}) async {
  final call = _callServiceRef;
  if (call == null) return;

  final payload = IncomingCallPayload.fromFcm(data);
  final activeUserId = SessionService().userId;

  if (payload.usuarioId == null || payload.usuarioId == activeUserId) {
    call.handleIncomingCall(data);
    if (autoAccept) call.requestAutoAccept();
    return;
  }

  // Es para otra cuenta. Si la activa ya está en una llamada, no hay forma
  // de interrumpirla para cambiar -- se ignora y el llamador recibe el
  // timeout normal.
  if (call.hasActiveCall) return;

  SavedAccount? target;
  for (final account in await SavedAccountsService().getAll()) {
    if (account.userId == payload.usuarioId) {
      target = account;
      break;
    }
  }
  // Cuenta no guardada en este dispositivo (ej. se "olvidó" desde el
  // selector): no hay credenciales locales con qué cambiar. No se muestra
  // ningún aviso -- filtraría la existencia de esa cuenta a quien tenga el
  // dispositivo en mano ahora. El llamador recibe el timeout normal.
  if (target == null) return;

  final context = navigatorKey.currentContext;
  if (context == null) return;
  if (!context.mounted) return;
  final confirmed = await AppDialog.confirm(
    context,
    title: 'Llamada para otra cuenta',
    message:
        'Tienes una llamada entrante en ${target.email}. '
        'Para contestar hay que cambiar a esa cuenta.',
    confirmLabel: 'Cambiar y contestar',
    confirmColor: AppTheme.primaryColor,
  );
  if (!confirmed) return;
  if (!await _switchActiveAccountForCall(target)) return;

  call.handleIncomingCall(data);
  if (autoAccept) call.requestAutoAccept();
}

/// Reactiva [account] como la sesión activa del dispositivo (mismo efecto
/// que "Cambiar de cuenta" en el selector de login) para poder contestar
/// una llamada dirigida a ella. A diferencia de `_switchToAccount` en
/// `login_screen.dart`, corre fuera del árbol de widgets normal (llamada
/// desde un handler FCM), así que usa las referencias globales de este
/// archivo y `navigatorKey` en vez de un `BuildContext` de pantalla.
Future<bool> _switchActiveAccountForCall(SavedAccount account) async {
  final auth = await AuthServiceFactory.create().refreshAccessToken(
    account.refreshToken,
  );

  if (auth == null) {
    await SavedAccountsService().remove(account.userId);
    final context = navigatorKey.currentContext;
    if (context != null && context.mounted) {
      await AppDialog.blocked(
        context,
        title: 'Sesión expirada',
        message:
            'Tu sesión con ${account.email} expiró. Inicia sesión de nuevo para contestar.',
      );
    }
    return false;
  }

  await SessionService().updateTokens(auth);
  await SavedAccountsService().remember(
    SavedAccount(
      userId: auth.userId,
      email: account.email,
      role: auth.userRole,
      refreshToken: auth.refreshToken ?? account.refreshToken,
    ),
  );

  // forceRegister, no ensureRegistered: esta cuenta puede haber quedado
  // con cuenta_dispositivo.activo=False si antes se "cambió de cuenta sin
  // cerrar sesión" desde este dispositivo (deactivateOnThisDevice). El
  // token FCM en sí no cambió, así que ensureRegistered (que compara
  // tokens) no reenviaría nada y activo seguiría en False -- la cuenta
  // quedaría muda para siempre en este dispositivo pese a estar realmente
  // activa ahora. register_device siempre reactiva activo=True al vuelo.
  unawaited(
    FcmRegistrationService.defaultInstance().forceRegister(auth.userId),
  );
  _chatServiceRef?.disconnect();
  unawaited(_chatServiceRef?.connect());
  _notificationServiceRef?.reset();
  unawaited(_notificationServiceRef?.fetchNotifications());

  navigatorKey.currentState?.pushNamedAndRemoveUntil(
    auth.isProveedor ? AppRoutes.providerLayout : AppRoutes.clienteShell,
    (route) => false,
  );
  return true;
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Instrumentación TEMPORAL de diagnóstico (ver investigación de delay de
  // notificaciones push): momento en que este isolate empezó a procesar el
  // mensaje -- se reporta junto con el instante en que se llamó show() en
  // cada showBg() de abajo.
  final receivedAt = DateTime.now();
  debugPrint(
    '[FCM Background] recibido messageId=${message.messageId} '
    'type=${message.data['type']} data=${message.data}',
  );
  await _localPlugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ),
  );

  final type = message.data['type'] as String?;

  // Helpers para leer title/body del payload (el backend los incluye en data)
  String msgTitle(String fallback) =>
      (message.data['title'] as String?)?.isNotEmpty == true
      ? message.data['title'] as String
      : fallback;
  String msgBody(String fallback) =>
      (message.data['body'] as String?)?.isNotEmpty == true
      ? message.data['body'] as String
      : fallback;

  // Este isolate no comparte memoria con la app -- cada notificación que
  // se muestra acá suma 1 al badge persistido en SharedPreferences. Es una
  // aproximación optimista: en cuanto la app vuelve a foreground,
  // NotificationService.fetchUnreadCount() la corrige con el valor real.
  Future<void> showBg(
    int id,
    String? title,
    String? body,
    NotificationDetails details, {
    String? payload,
  }) async {
    // Instrumentación TEMPORAL de diagnóstico: instante justo antes de
    // llamar show() -- el delta contra `receivedAt` es lo que separa
    // "FCM entregó el mensaje" de "se mostró el banner" (ver punto 8 del
    // diagnóstico). Se awaitea (no unawaited): este isolate se cierra en
    // cuanto el Future del handler completa, así que un reporte fire-and-
    // forget podría nunca llegar a salir.
    final showCalledAt = DateTime.now();
    await _localPlugin.show(id, title, body, details, payload: payload);
    await AppBadgeService.increment();
    await NotificationDeliveryTraceService.report(
      fcmMessageId: message.messageId,
      receivedByFlutterAt: receivedAt,
      localNotificationShowCalledAt: showCalledAt,
      appState: 'background',
    );
  }

  try {
    switch (type) {
      case 'incoming_call':
        await showBg(
          _kIncomingCallNotifId,
          msgTitle('Llamada entrante'),
          msgBody(
            message.data['caller_name'] as String? ?? 'Tienes una llamada',
          ),
          const NotificationDetails(android: _callChannel),
          payload: _encodePayload(message.data),
        );
      case 'call_accepted':
        await showBg(
          message.hashCode,
          msgTitle('Llamada aceptada'),
          msgBody('Tu llamada fue aceptada — toca para conectarte'),
          const NotificationDetails(android: _defaultChannel),
          payload: _encodePayload(message.data),
        );
      case 'call_timeout':
        await showBg(
          message.hashCode,
          msgTitle('Llamada sin respuesta'),
          msgBody('La llamada no fue contestada'),
          const NotificationDetails(android: _defaultChannel),
          payload: _encodePayload(message.data),
        );
      case 'call_rejected':
        await showBg(
          message.hashCode,
          msgTitle('Llamada rechazada'),
          msgBody('La llamada fue rechazada'),
          const NotificationDetails(android: _defaultChannel),
          payload: _encodePayload(message.data),
        );
      case 'call_ended':
        await showBg(
          message.hashCode,
          msgTitle('Llamada finalizada'),
          msgBody('La llamada ha terminado'),
          const NotificationDetails(android: _defaultChannel),
          payload: _encodePayload(message.data),
        );
      case 'CHAT_MESSAGE':
        final convIdStr = message.data['conversacion_id'] as String?;
        await showBg(
          message.hashCode,
          msgTitle(message.data['sender_name'] as String? ?? 'Mensaje nuevo'),
          msgBody(message.data['preview'] as String? ?? ''),
          const NotificationDetails(android: _chatChannel),
          payload:
              'type=CHAT_MESSAGE'
              '${convIdStr != null ? '&conversacion_id=$convIdStr' : ''}',
        );
      case 'NEW_OFFER':
      case 'OFFER_UPDATED':
      case 'NEW_REQUEST':
      case 'REQUEST_UPDATED':
      case 'OFFER_ACCEPTED':
        await showBg(
          message.hashCode,
          msgTitle('Nueva oferta'),
          msgBody(''),
          const NotificationDetails(android: _offerChannel),
          payload: _encodePayload(message.data),
        );

      case 'DELIVERY_CONFIRMED':
      case 'DELIVERY_STATUS_UPDATED':
      case 'DELIVERY_CONFIRMATION_REMINDER_CLIENT':
      case 'DELIVERY_PREPARATION_REMINDER_PROVIDER':
      case 'TRANSACTION_VALIDATED':
      case 'TRANSACTION_REJECTED':
      case 'NEW_PAYMENT_VOUCHER':
      case 'NEW_LOCAL_PAYMENT_ORDER':
      case 'ORDER_CONFIRMED':
      case 'PAYMENT_SUBMITTED':
        await showBg(
          message.hashCode,
          msgTitle('Actualización de tu pedido'),
          msgBody(''),
          const NotificationDetails(android: _offerChannel),
          payload: _encodePayload(message.data),
        );

      default:
        // Resto de tipos (DISPUTE_*, ORDER_AUTO_CLOSED, RESERVATION_*,
        // LOW_RATING_RECEIVED, etc.) -- el backend siempre manda title/body
        // en `data` (ver notification_fcm_service.py/_send_to_users), así
        // que un único default genérico cubre todos sin duplicar un case
        // por tipo. Réplica exacta del `default` de _handleForegroundMessage.
        final defTitle = message.data['title'] as String?;
        final defBody = message.data['body'] as String?;
        if (defTitle != null || defBody != null) {
          await showBg(
            message.hashCode,
            defTitle,
            defBody,
            const NotificationDetails(android: _defaultChannel),
            payload: message.data.isNotEmpty
                ? _encodePayload(message.data)
                : null,
          );
        }
    }
  } catch (e) {
    // Si falla el canal de llamada (fullScreenIntent/sound), intentar con canal básico
    debugPrint('[FCM Background] Error mostrando notificación: $e');
    if (type == 'incoming_call') {
      await showBg(
        _kIncomingCallNotifId,
        msgTitle('Llamada entrante'),
        msgBody(message.data['caller_name'] as String? ?? 'Tienes una llamada'),
        const NotificationDetails(android: _defaultChannel),
        payload: _encodePayload(message.data),
      );
    }
  }
}

Future<void> initializeNotificationFCMServices() async {
  await _localPlugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ),
    onDidReceiveNotificationResponse: _onNotificationTap,
  );

  await FirebaseMessaging.instance.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );

  await _localPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestNotificationsPermission();

  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );

  FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
  FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageOpenedApp);

  // Re-registrar token cuando Firebase lo rota automáticamente
  // (reinstalación de app, reset de instancia, rotación periódica de Firebase).
  FirebaseMessaging.instance.onTokenRefresh.listen((_) {
    // forceRegister ignora la bandera persistida y registra el token rotado.
    final userId = SessionService().userId;
    if (userId != null) {
      FcmRegistrationService.defaultInstance().forceRegister(userId);
    }
  });
}

/// El badge de la tab "Recibe" solo debe marcarse cuando la entrega llega a
/// un estado que de verdad le pide algo al cliente: retirarla/recibirla. El
/// resto de transiciones (preparación, cancelada, etc.) son informativas y
/// no deben inflar el contador — de ahí que no baste con "cambió de estado".
bool _requiereConfirmacionCliente(String? estadoEntrega) {
  if (estadoEntrega == null || estadoEntrega.isEmpty) return false;
  final status = DeliveryStatusExtension.fromDatabaseValue(estadoEntrega);
  return status == DeliveryStatus.readyForPickup ||
      status == DeliveryStatus.inTransit;
}

/// Dispara el `RefreshSignal`/`NavBadgeSignal` correspondiente al tipo de
/// evento, para que las pantallas embebidas (tabs) y el badge del navbar
/// queden sincronizados sin importar si el mensaje llegó en foreground o si
/// el usuario tocó el push / abrió la app en frío (ver `_navigateFromNotificationData`,
/// que comparte esta misma lógica).
void _syncSignalsForType(String? type, Map<String, dynamic> data) {
  switch (type) {
    case 'NEW_OFFER':
    case 'OFFER_UPDATED':
      final solicitudId = int.tryParse(data['solicitud_id']?.toString() ?? '');
      final offerId = int.tryParse(data['offer_id']?.toString() ?? '');
      if (solicitudId != null && offerId != null) {
        _navBadgeSignalRef?.markOferta(solicitudId, offerId);
      }
      _ofertasRefreshSignalRef?.notify();

    case 'NEW_REQUEST':
    case 'REQUEST_UPDATED':
    case 'OFFER_ACCEPTED':
      _pedidosRefreshSignalRef?.notify();

    case 'DELIVERY_STATUS_UPDATED':
    case 'DELIVERY_CONFIRMATION_REMINDER_CLIENT':
      if (_requiereConfirmacionCliente(data['estado_entrega'] as String?)) {
        final transaccionId = int.tryParse(
          data['transaccion_id']?.toString() ?? '',
        );
        if (transaccionId != null) {
          _navBadgeSignalRef?.markEntrega(transaccionId);
        }
      }
      _entregasRefreshSignalRef?.notify();

    case 'DELIVERY_CONFIRMED':
    case 'DELIVERY_PREPARATION_REMINDER_PROVIDER':
    case 'TRANSACTION_VALIDATED':
    case 'NEW_LOCAL_PAYMENT_ORDER':
    case 'ORDER_CONFIRMED':
      _entregasRefreshSignalRef?.notify();

    case 'TRANSACTION_REJECTED':
      final transaccionId = int.tryParse(
        data['transaccion_id']?.toString() ?? '',
      );
      if (transaccionId != null) {
        _navBadgeSignalRef?.markEntrega(transaccionId);
      }
      _entregasRefreshSignalRef?.notify();

    case 'NEW_PAYMENT_VOUCHER':
      _pagosRefreshSignalRef?.notify();

    case 'ORDER_AWAITING_PROVIDER':
      // El proveedor tiene un pedido esperando su confirmación, con reloj.
      _pedidosRefreshSignalRef?.notify();

    case 'ORDER_CONFIRMED_BY_PROVIDER':
    case 'ORDER_DECLINED_BY_PROVIDER':
      // Se resolvió la confirmación: o el cliente ya puede pagar, o su pedido
      // volvió a recibir ofertas.
      _ofertasRefreshSignalRef?.notify();
      _pedidosRefreshSignalRef?.notify();

    case 'REQUEST_EXPIRED':
      // El pedido venció: su lista y la del proveedor cambiaron.
      _pedidosRefreshSignalRef?.notify();
      _ofertasRefreshSignalRef?.notify();

    case 'OFFER_RETRACTED':
      // La oferta se canceló sola y el pedido salió del radio del proveedor:
      // desaparece tanto de sus ofertas como de su listado de pedidos.
      _ofertasRefreshSignalRef?.notify();
      _pedidosRefreshSignalRef?.notify();

    case 'OFFER_CANCELLED_ACCOUNT_CLOSED':
      // El cliente eliminó/suspendió su cuenta -- su pedido se canceló solo
      // y esta oferta quedó sin destino. Mismo efecto que OFFER_RETRACTED.
      _ofertasRefreshSignalRef?.notify();
      _pedidosRefreshSignalRef?.notify();

    case 'OFFER_WITHDRAWN_ACCOUNT_CLOSED':
      // El negocio eliminó/suspendió su cuenta -- su oferta sobre este
      // pedido se retiró sola. mis_pedidos_screen.dart (la tab "Pide" del
      // cliente) escucha esta misma señal para refrescar el conteo de
      // ofertas de cada pedido.
      _ofertasRefreshSignalRef?.notify();

    case 'DISPUTE_RESOLVED':
    case 'DELIVERY_REGISTERED':
    case 'DISPUTE_OPENED':
    case 'ORDER_AUTO_CLOSED':
      // El cierre de la entrega mueve la pestaña de ambos actores.
      _entregasRefreshSignalRef?.notify();

    case 'RESERVATION_EXPIRING':
      // Todavía no cambió nada de estado: solo hay que traer el vencimiento
      // fresco para que la cuenta regresiva no quede corriendo con un valor
      // viejo.
      _ofertasRefreshSignalRef?.notify();

    case 'RESERVATION_EXPIRED':
      // La reserva se liberó sola: el pedido del cliente vuelve a recibir
      // ofertas y la del proveedor vuelve a estar activa, así que ambas
      // listas quedaron desactualizadas.
      _ofertasRefreshSignalRef?.notify();
      _pedidosRefreshSignalRef?.notify();

    case 'INTERNAL_NOTE_ADDED':
      // Nadie escuchaba este tipo hasta ahora: la campana ya se actualizaba
      // sola (WS `notificacion_nueva`), pero en background/cold start eso
      // no corre -- una nota nueva puede cambiar si sigue teniendo sentido
      // ofertar, así que la lista de pedidos se refresca igual.
      _pedidosRefreshSignalRef?.notify();

    case 'TRANSFER_PROPOSED':
      // Bandeja de traslados pendientes (Fase 4): no es una pestaña
      // embebida, pero el pedido reclamado por el destino puede
      // desaparecer de la bandeja de otros locales de la red.
      _pedidosRefreshSignalRef?.notify();

    case 'TRANSFER_RESOLVED':
      // Si el destino aceptó, la Oferta cambió de local_id -- para un
      // miembro delegado eso la saca de su "Mis ofertas" filtrada.
      _ofertasRefreshSignalRef?.notify();
      _pedidosRefreshSignalRef?.notify();

    case 'TRANSFER_UNATTENDED':
      // La cadena se agotó y el reclamo se liberó: el pedido vuelve a
      // aparecer disponible para toda la red.
      _pedidosRefreshSignalRef?.notify();

    case 'CHAT_MESSAGE':
      _chatRefreshSignalRef?.notify();
  }
}

Future<void> _handleForegroundMessage(RemoteMessage message) async {
  // Instrumentación TEMPORAL de diagnóstico (ver investigación de delay de
  // notificaciones push): en foreground el banner se pinta en el mismo
  // tick de este handler (sin scheduling del SO de por medio), así que un
  // único timestamp basta para ambos campos -- sirve de control/baseline
  // contra el caso background, que sí puede tener delay entre ambos.
  final receivedAt = DateTime.now();
  unawaited(
    NotificationDeliveryTraceService.report(
      fcmMessageId: message.messageId,
      receivedByFlutterAt: receivedAt,
      localNotificationShowCalledAt: receivedAt,
      appState: 'foreground',
    ),
  );
  final type = message.data['type'] as String?;
  debugPrint(
    '[FCM Foreground] recibido messageId=${message.messageId} '
    'type=$type data=${message.data}',
  );
  _syncSignalsForType(type, message.data);

  switch (type) {
    case 'incoming_call':
      await routeIncomingCall(message.data);
      // Canal silencioso (sin banner ni sonido): IncomingCallScreen ya ocupa la pantalla
      // y FlutterRingtonePlayer ya toca el tono. La notificación solo vive en la bandeja
      // por si el usuario minimiza y necesita contestar/colgar desde ahí.
      await _localPlugin.show(
        _kIncomingCallNotifId,
        message.data['title'] as String? ?? 'Llamada entrante',
        message.data['caller_name'] as String? ?? 'Tienes una llamada entrante',
        const NotificationDetails(android: _callChannelForeground),
        payload: _encodePayload(message.data),
      );

    case 'call_accepted':
      await _callServiceRef?.handleCallAccepted(message.data);
      _notificationServiceRef?.addLocalNotification(
        title: 'Llamada aceptada',
        body: 'Tu llamada fue aceptada',
        type: 'CALL_ACCEPTED',
        data: {'call_id': message.data['call_id']},
        targetRoute: '/calls',
      );

    case 'call_accepted_elsewhere':
      _callServiceRef?.handleCallAcceptedElsewhere(message.data);
      await cancelIncomingCallNotification();

    case 'call_rejected':
      _callServiceRef?.handleCallRejected(message.data);
      final rTitle = message.data['title'] as String? ?? 'Llamada rechazada';
      final rBody =
          message.data['body'] as String? ?? 'Tu llamada fue rechazada';
      await _localPlugin.show(
        message.hashCode,
        rTitle,
        rBody,
        const NotificationDetails(android: _defaultChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: rTitle,
        body: rBody,
        type: 'CALL_REJECTED',
        data: {'call_id': message.data['call_id']},
        targetRoute: message.data['target_route'] as String? ?? '/calls',
      );

    case 'call_ended':
      await _callServiceRef?.handleCallEnded(message.data);
      await cancelIncomingCallNotification();

    case 'call_timeout':
      _callServiceRef?.handleCallTimeout(message.data);
      await cancelIncomingCallNotification();
      final tTitle =
          message.data['title'] as String? ?? 'Llamada sin respuesta';
      final tBody =
          message.data['body'] as String? ?? 'La llamada no fue contestada';
      await _localPlugin.show(
        message.hashCode,
        tTitle,
        tBody,
        const NotificationDetails(android: _defaultChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: tTitle,
        body: tBody,
        type: 'CALL_MISSED',
        data: {'call_id': message.data['call_id']},
        targetRoute: message.data['target_route'] as String? ?? '/calls',
      );

    case 'NEW_OFFER':
    case 'OFFER_UPDATED':
      // Notificación de oferta con botón "Ver oferta"
      final offerNotif = message.notification;
      final offerTitle =
          offerNotif?.title ??
          message.data['title'] as String? ??
          'Nueva oferta';
      final offerBody =
          offerNotif?.body ?? message.data['body'] as String? ?? '';
      await _localPlugin.show(
        message.hashCode,
        offerTitle,
        offerBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: offerTitle,
        body: offerBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'NEW_REQUEST':
      final nrNotif = message.notification;
      final nrTitle =
          nrNotif?.title ??
          message.data['title'] as String? ??
          'Nuevo pedido disponible';
      final nrBody = nrNotif?.body ?? message.data['body'] as String? ?? '';
      await _localPlugin.show(
        message.hashCode,
        nrTitle,
        nrBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: nrTitle,
        body: nrBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'REQUEST_UPDATED':
    case 'OFFER_ACCEPTED':
      final reqNotif = message.notification;
      final reqTitle =
          reqNotif?.title ??
          message.data['title'] as String? ??
          'Actualización';
      final reqBody = reqNotif?.body ?? message.data['body'] as String? ?? '';
      await _localPlugin.show(
        message.hashCode,
        reqTitle,
        reqBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: reqTitle,
        body: reqBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'DELIVERY_CONFIRMED':
      final deliveryNotif = message.notification;
      final deliveryTitle =
          deliveryNotif?.title ??
          message.data['title'] as String? ??
          'Entrega confirmada';
      final deliveryBody =
          deliveryNotif?.body ??
          message.data['body'] as String? ??
          'El cliente confirmó la recepción. Califica tu experiencia.';
      await _localPlugin.show(
        message.hashCode,
        deliveryTitle,
        deliveryBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: deliveryTitle,
        body: deliveryBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'DELIVERY_STATUS_UPDATED':
    case 'DELIVERY_CONFIRMATION_REMINDER_CLIENT':
    case 'DELIVERY_PREPARATION_REMINDER_PROVIDER':
      final statusNotif = message.notification;
      final statusTitle =
          statusNotif?.title ??
          message.data['title'] as String? ??
          'Actualización de entrega';
      final statusBody =
          statusNotif?.body ??
          message.data['body'] as String? ??
          'Tu pedido fue actualizado.';
      await _localPlugin.show(
        message.hashCode,
        statusTitle,
        statusBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: statusTitle,
        body: statusBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'TRANSACTION_VALIDATED':
      final txNotif = message.notification;
      final txTitle =
          txNotif?.title ?? message.data['title'] as String? ?? 'Pago validado';
      final txBody =
          txNotif?.body ??
          message.data['body'] as String? ??
          'Tu comprobante fue validado por el negocio.';
      await _localPlugin.show(
        message.hashCode,
        txTitle,
        txBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: txTitle,
        body: txBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );
    // No marca el badge de "Recibe": el pago validado no le pide nada al
    // cliente todavía (falta que el proveedor prepare/despache). Push
    // para el cliente (ver navigateToEntregaDetalle), no para Cobros.

    case 'TRANSACTION_REJECTED':
      final rejNotif = message.notification;
      final rejTitle =
          rejNotif?.title ??
          message.data['title'] as String? ??
          'Comprobante rechazado';
      final rejBody =
          rejNotif?.body ??
          message.data['body'] as String? ??
          'El negocio no pudo validar tu comprobante.';
      await _localPlugin.show(
        message.hashCode,
        rejTitle,
        rejBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: rejTitle,
        body: rejBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'NEW_PAYMENT_VOUCHER':
      // Push para el proveedor (ver navigateToPagosProveedor), a diferencia
      // de TRANSACTION_VALIDATED.
      final voucherNotif = message.notification;
      final voucherTitle =
          voucherNotif?.title ??
          message.data['title'] as String? ??
          'Nuevo comprobante de pago';
      final voucherBody =
          voucherNotif?.body ??
          message.data['body'] as String? ??
          'Un cliente subió un comprobante. Revísalo en Cobros.';
      await _localPlugin.show(
        message.hashCode,
        voucherTitle,
        voucherBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: voucherTitle,
        body: voucherBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'NEW_LOCAL_PAYMENT_ORDER':
      // Push para el proveedor: pago en tienda, sin comprobante que
      // revisar — el pedido ya está listo para preparar (ver
      // navigateToEntregaDetalle).
      final localPaymentNotif = message.notification;
      final localPaymentTitle =
          localPaymentNotif?.title ??
          message.data['title'] as String? ??
          'Nuevo pedido para preparar';
      final localPaymentBody =
          localPaymentNotif?.body ??
          message.data['body'] as String? ??
          'Prepara el pedido';
      await _localPlugin.show(
        message.hashCode,
        localPaymentTitle,
        localPaymentBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: localPaymentTitle,
        body: localPaymentBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'ORDER_CONFIRMED':
      // Confirmación al CLIENTE de su propio pedido con pago local — la
      // Entrega ya existe (ver navigateToEntregaDetalle).
      final orderConfNotif = message.notification;
      final orderConfTitle =
          orderConfNotif?.title ??
          message.data['title'] as String? ??
          'Pedido confirmado';
      final orderConfBody =
          orderConfNotif?.body ??
          message.data['body'] as String? ??
          'El negocio ya está preparando tu pedido.';
      await _localPlugin.show(
        message.hashCode,
        orderConfTitle,
        orderConfBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: orderConfTitle,
        body: orderConfBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'PAYMENT_SUBMITTED':
      // Confirmación al CLIENTE de que su comprobante quedó enviado — sin
      // Entrega todavía (falta que el proveedor lo valide), así que no
      // toca EntregasRefreshSignal ni el badge, solo la campana.
      final paySubNotif = message.notification;
      final paySubTitle =
          paySubNotif?.title ??
          message.data['title'] as String? ??
          'Comprobante enviado';
      final paySubBody =
          paySubNotif?.body ??
          message.data['body'] as String? ??
          'Te avisaremos cuando el negocio lo valide.';
      await _localPlugin.show(
        message.hashCode,
        paySubTitle,
        paySubBody,
        const NotificationDetails(android: _offerChannel),
        payload: _encodePayload(message.data),
      );
      _notificationServiceRef?.addLocalNotification(
        title: paySubTitle,
        body: paySubBody,
        type: type!,
        data: Map<String, dynamic>.from(message.data),
      );

    case 'CHAT_MESSAGE':
      // Mensaje de chat cuando la app está en foreground pero sin WS activo.
      // handleChatPush ya dispara showChatLocalNotification (banner + campana)
      // vía _showNotifFn — no duplicar esa llamada acá.
      _chatServiceRef?.handleChatPush(message.data);

    default:
      // Notificación general sin tipo conocido
      final notif = message.notification;
      final title = notif?.title ?? message.data['title'] as String?;
      final body = notif?.body ?? message.data['body'] as String?;
      if (title != null || body != null) {
        await _localPlugin.show(
          message.hashCode,
          title,
          body,
          const NotificationDetails(android: _defaultChannel),
          payload: message.data.isNotEmpty
              ? _encodePayload(message.data)
              : null,
        );
        _notificationServiceRef?.addLocalNotification(
          title: title ?? '',
          body: body ?? '',
          type: message.data['type'] as String? ?? 'GENERAL',
          data: message.data.isNotEmpty
              ? Map<String, dynamic>.from(message.data)
              : null,
          targetRoute: message.data['target_route'] as String?,
        );
      }
  }
}

Future<void> _handleMessageOpenedApp(RemoteMessage message) async {
  final type = message.data['type'] as String?;
  if (type == 'incoming_call') {
    await routeIncomingCall(message.data);
  } else if (type == 'call_accepted') {
    await _callServiceRef?.handleCallAccepted(message.data);
  } else if (type == 'CHAT_MESSAGE') {
    _chatServiceRef?.handleChatPush(message.data);
    _navigateFromNotificationData(message.data);
  } else {
    _navigateFromNotificationData(message.data);
  }
}

void _onNotificationTap(NotificationResponse response) {
  // ── Botones de la notificación persistente de llamada activa ──────────
  if (response.actionId == 'end_call') {
    _callServiceRef?.endCall();
    return;
  }
  if (response.actionId == 'return_to_call' ||
      response.payload == 'ongoing_call') {
    goToActiveCallScreen();
    return;
  }

  // ── Botón "Contestar" de la notificación de llamada entrante ──────────
  if (response.actionId == 'answer_call') {
    // Solicitar auto-aceptar; IncomingCallScreen lo consumirá al montarse/activarse
    _callServiceRef?.requestAutoAccept();
    // Si la llamada aún no está registrada (app terminada o primer arranque), registrarla
    if (_callServiceRef?.hasActiveCall != true) {
      final payload = response.payload;
      if (payload != null) {
        unawaited(routeIncomingCall(_decodePayload(payload)));
      }
    }
    return;
  }

  // ── Botón "Ver oferta" de la notificación de nueva oferta ─────────────
  if (response.actionId == 'view_offer') {
    final payload = response.payload;
    if (payload != null) _navigateFromNotificationData(_decodePayload(payload));
    return;
  }

  // ── Tap genérico en payload ────────────────────────────────────────────
  final payload = response.payload;
  if (payload == null) return;

  final data = _decodePayload(payload);
  final type = data['type'] as String?;

  if (type == 'incoming_call') {
    unawaited(routeIncomingCall(data));
  } else if (type == 'call_accepted') {
    _callServiceRef?.handleCallAccepted(data);
  } else {
    _navigateFromNotificationData(data);
  }
}

/// Navegación desde datos de notificación — fuente única de verdad,
/// compartida entre: tap en push (background/foreground, ver
/// _handleMessageOpenedApp/_onNotificationTap), cold start
/// (app_bootstrap.dart, vía getInitialMessage) y tap en la bandeja de
/// notificaciones in-app (notifications_screen.dart).
void navigateFromNotificationData(Map<String, dynamic> data) {
  _navigateFromNotificationData(data);
}

void _navigateFromNotificationData(Map<String, dynamic> data) {
  final type = data['type'] as String?;
  _syncSignalsForType(type, data);

  switch (type) {
    case 'CHAT_MESSAGE':
      navigateToChatFromNotification(data);
    case 'NEW_REQUEST':
      navigateToNewRequest(data);
    case 'NEW_OFFER':
    case 'OFFER_UPDATED':
    case 'new_offer':
      navigateToOfertaDetalle(data);
    case 'OFFER_ACCEPTED':
      navigateToOfferAccepted(data);
    case 'REQUEST_UPDATED':
      navigateToRequestUpdated(data);
    case 'TRANSACTION_VALIDATED':
    case 'TRANSACTION_REJECTED':
    case 'DELIVERY_STATUS_UPDATED':
    case 'DELIVERY_CONFIRMATION_REMINDER_CLIENT':
    case 'DELIVERY_PREPARATION_REMINDER_PROVIDER':
    case 'LOW_RATING_RECEIVED':
    case 'NEW_LOCAL_PAYMENT_ORDER':
    case 'ORDER_CONFIRMED':
      navigateToEntregaDetalle(data);
    case 'DELIVERY_CONFIRMED':
      navigateToCalificacion(data);
    case 'NEW_PAYMENT_VOUCHER':
      navigateToPagosProveedor();
    case 'OFFER_RETRACTED':
    case 'OFFER_CANCELLED_ACCOUNT_CLOSED':
      navigateToOfertaRetirada();
    case 'OFFER_WITHDRAWN_ACCOUNT_CLOSED':
      navigateToPedidosConOfertaRetirada();
    case 'IDENTITY_APPROVED':
      navigateToIdentityApproved(data);
    case 'IDENTITY_REJECTED':
      navigateToIdentityRejected(data);
    case 'PROVIDER_IDENTITY_APPROVED':
    case 'PROVIDER_ACCOUNT_APPROVED':
      navigateToProviderIdentityApproved(data);
    case 'PROVIDER_IDENTITY_REJECTED':
    case 'PROVIDER_ACCOUNT_REJECTED':
      navigateToProviderIdentityRejected(data);
    // Sin pantalla propia de llamada finalizada/rechazada/sin respuesta:
    // igual que en la bandeja in-app, se ofrece el chat como siguiente
    // paso razonable.
    case 'call_timeout':
    case 'call_rejected':
    case 'call_ended':
      navigateToChatFromNotification(data);
    default:
      _notificationServiceRef?.fetchNotifications();
  }
}

void navigateToChatFromNotification(Map<String, dynamic> data) {
  final convId = int.tryParse(data['conversacion_id']?.toString() ?? '');
  if (convId != null) {
    _navigateToConversacion(convId);
  } else {
    _navigateToChatList();
  }
}

void _navigateToConversacion(int conversacionId) {
  // Necesitamos el contexto para leer ChatService; usamos el navigator + builder
  final context = navigatorKey.currentContext;
  if (context == null) {
    _navigateToChatList();
    return;
  }
  // Cargar la conversación y navegar de forma async
  _chatServiceRef
      ?.fetchConversacion(conversacionId)
      .then((conv) {
        if (conv != null) {
          navigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => ConversacionScreen(conversacion: conv),
            ),
          );
        } else {
          _navigateToChatList();
        }
      })
      .catchError((_) {
        _navigateToChatList();
        return null;
      });
}

void _navigateToChatList() {
  navigatorKey.currentState?.push(
    MaterialPageRoute(builder: (_) => const ChatListScreen()),
  );
}

SolicitudListItem _stubSolicitud(int solicitudId, {String? titulo}) {
  return SolicitudListItem(
    id: solicitudId,
    titulo: titulo ?? 'Pedido #$solicitudId',
    descripcion: '',
    tipoSolicitud: TipoSolicitudEnum.producto,
    imagenId: null,
    estado: EstadoSolicitudEnum.activo,
    cantidadOfertas: 0,
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

Future<OfertaListItem?> _fetchOfertaForSolicitud(int solicitudId) async {
  final service = OfertaService();
  try {
    final response = await service.getMyOffers(
      solicitudId: solicitudId,
      limit: 1,
    );
    return response.items.isNotEmpty ? response.items.first : null;
  } catch (_) {
    return null;
  } finally {
    service.dispose();
  }
}

/// Todas las funciones de acá abajo enrutan **al shell**, no al Navigator
/// raíz: piden la tab del flujo y, si hace falta, empujan el detalle dentro
/// del Navigator de esa tab. Así una notificación aterriza exactamente en la
/// misma pantalla que se ve al tocar la pestaña — con su mismo layout, con la
/// barra de navegación puesta y sin una segunda instancia viva en paralelo.
Future<void> navigateToNewRequest(Map<String, dynamic> data) async {
  final solicitudId = int.tryParse(data['solicitud_id']?.toString() ?? '');
  if (solicitudId == null) return;
  final titulo = data['titulo'] as String?;
  // Si ya ofertó para esta solicitud (p. ej. la notificación llegó
  // atrasada), no debe entrar al formulario en blanco: se precarga la
  // oferta existente igual que en navigateToOfferAccepted/RequestUpdated.
  final oferta = await _fetchOfertaForSolicitud(solicitudId);
  _shellNavigationSignalRef?.go(
    ShellAudience.proveedor,
    ProviderTab.misOfertas,
    screen: (_) => RequestDetailScreen(
      solicitud: _stubSolicitud(solicitudId, titulo: titulo),
      existingOffer: oferta,
    ),
  );
}

void navigateToOfertaDetalle(Map<String, dynamic> data) {
  final solicitudId = int.tryParse(data['solicitud_id']?.toString() ?? '');
  final offerId = int.tryParse(data['offer_id']?.toString() ?? '');
  if (solicitudId == null || offerId == null) return;
  _shellNavigationSignalRef?.go(ShellAudience.cliente, ClienteTab.paga);
}

/// La oferta quedó fuera de cobertura: aterriza en la lista de ofertas del
/// proveedor y no en el detalle del pedido, que ya no puede volver a ofertar.
void navigateToOfertaRetirada() {
  _shellNavigationSignalRef?.go(
    ShellAudience.proveedor,
    ProviderTab.misOfertas,
  );
}

/// Una oferta sobre uno de mis pedidos se retiró sola (el negocio eliminó/
/// suspendió su cuenta) -- aterriza en "Pide", donde el cliente ve el
/// conteo de ofertas de cada pedido actualizado.
void navigateToPedidosConOfertaRetirada() {
  _shellNavigationSignalRef?.go(ShellAudience.cliente, ClienteTab.pide);
}

/// La cuenta quedó verificada (Nivel 1 aprobado) -- aterriza en "Paga" para
/// que el cliente pueda retomar de inmediato lo que estaba bloqueado.
void navigateToIdentityApproved(Map<String, dynamic> data) {
  _shellNavigationSignalRef?.go(ShellAudience.cliente, ClienteTab.paga);
}

/// La solicitud de identidad fue rechazada -- vuelve a "Editar perfil",
/// donde vive el formulario para ver el motivo y reenviar los documentos.
void navigateToIdentityRejected(Map<String, dynamic> data) {
  _shellNavigationSignalRef?.go(
    ShellAudience.cliente,
    ClienteTab.inicio,
    screen: (_) => const EditarPerfilScreen(),
  );
}

/// Nivel 1 del negocio (o una cuenta bancaria agregada después) fue
/// aprobado -- aterriza en el home del proveedor, donde vive el banner de
/// nivel/estado (ver ProviderLayout).
void navigateToProviderIdentityApproved(Map<String, dynamic> data) {
  _shellNavigationSignalRef?.go(ShellAudience.proveedor, ProviderTab.home);
}

/// La verificación del negocio o de una cuenta bancaria fue rechazada --
/// mismo destino que la aprobación, el proveedor ve el motivo desde el
/// banner de nivel o desde "Cuentas bancarias".
void navigateToProviderIdentityRejected(Map<String, dynamic> data) {
  _shellNavigationSignalRef?.go(ShellAudience.proveedor, ProviderTab.home);
}

// Rol-dependiente: el proveedor revisa/gestiona la solicitud (misma
// pantalla que al tocar una solicitud manualmente); el cliente va a la
// tab "Paga" (ver navigateToOfertaDetalle).
Future<void> navigateToOfferAccepted(Map<String, dynamic> data) async {
  final solicitudId = int.tryParse(data['solicitud_id']?.toString() ?? '');
  final offerId = int.tryParse(data['offer_id']?.toString() ?? '');
  if (solicitudId == null || offerId == null) return;

  if (SessionService().isProveedor) {
    final oferta = await _fetchOfertaForSolicitud(solicitudId);
    _shellNavigationSignalRef?.go(
      ShellAudience.proveedor,
      ProviderTab.misOfertas,
      screen: (_) => RequestDetailScreen(
        solicitud: _stubSolicitud(solicitudId),
        existingOffer: oferta,
      ),
    );
  } else {
    _shellNavigationSignalRef?.go(ShellAudience.cliente, ClienteTab.paga);
  }
}

Future<void> navigateToRequestUpdated(Map<String, dynamic> data) async {
  final solicitudId = int.tryParse(data['solicitud_id']?.toString() ?? '');
  if (solicitudId == null) return;

  final oferta = await _fetchOfertaForSolicitud(solicitudId);
  _shellNavigationSignalRef?.go(
    ShellAudience.proveedor,
    ProviderTab.misOfertas,
    screen: (_) => RequestDetailScreen(
      solicitud: _stubSolicitud(solicitudId),
      existingOffer: oferta,
    ),
  );
}

// El backend incluye el nombre de la contraparte bajo distinta clave según
// a quién notifica: 'provider_name' en notificaciones al cliente,
// 'cliente_name' en notificaciones al proveedor.
String? _counterpartNameFromData(Map<String, dynamic> data) =>
    (data['provider_name'] as String?) ?? (data['cliente_name'] as String?);

/// La tab de entregas se llama "Entrega" en el proveedor y "Recibe" en el
/// cliente, pero es el mismo tramo del flujo: el destino se elige por rol.
({ShellAudience audience, int tab}) get _entregasDestination =>
    SessionService().isProveedor
    ? (audience: ShellAudience.proveedor, tab: ProviderTab.entregas)
    : (audience: ShellAudience.cliente, tab: ClienteTab.recibe);

void navigateToEntregaDetalle(Map<String, dynamic> data) {
  final transaccionId = int.tryParse(data['transaccion_id']?.toString() ?? '');
  if (transaccionId == null) return;

  final titulo = data['titulo'] as String?;
  final seed = (titulo != null && titulo.isNotEmpty)
      ? EntregaDetalleSeed(
          transaccionId: transaccionId,
          titulo: titulo,
          counterpartName: _counterpartNameFromData(data),
        )
      : null;

  final destination = _entregasDestination;
  _shellNavigationSignalRef?.go(
    destination.audience,
    destination.tab,
    screen: (_) =>
        EntregaDetalleScreen(transaccionId: transaccionId, seed: seed),
  );
}

void navigateToCalificacion(Map<String, dynamic> data) {
  final transaccionId = int.tryParse(data['transaccion_id']?.toString() ?? '');
  if (transaccionId == null) return;

  final titulo = data['titulo'] as String?;
  final montoTotal = double.tryParse(data['total']?.toString() ?? '');

  final destination = _entregasDestination;
  _shellNavigationSignalRef?.go(
    destination.audience,
    destination.tab,
    screen: (_) => CalificacionScreen(
      transaccionId: transaccionId,
      tituloSolicitud: (titulo != null && titulo.isNotEmpty) ? titulo : null,
      nombreContraparte: _counterpartNameFromData(data),
      montoTotal: montoTotal,
    ),
  );
}

void navigateToPagosProveedor() {
  _shellNavigationSignalRef?.go(ShellAudience.proveedor, ProviderTab.cobros);
}

String _encodePayload(Map<String, dynamic> data) => data.entries
    .map((e) => '${e.key}=${Uri.encodeComponent(e.value.toString())}')
    .join('&');

Map<String, dynamic> _decodePayload(String payload) {
  final result = <String, dynamic>{};
  for (final pair in payload.split('&')) {
    final idx = pair.indexOf('=');
    if (idx > 0) {
      result[pair.substring(0, idx)] = Uri.decodeComponent(
        pair.substring(idx + 1),
      );
    }
  }
  return result;
}
