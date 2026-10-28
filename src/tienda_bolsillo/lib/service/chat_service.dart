/// ChatService — WebSocket (modo ligero/activo), mensajes en tiempo real,
/// historial REST, lista de conversaciones y reconexión con backoff.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/chat_model.dart';
import 'package:tienda_bolsillo/service/cache_service.dart';

enum ChatWsState { disconnected, connecting, connected }

class ChatService extends ChangeNotifier with WidgetsBindingObserver {
  final AuthenticatedHttpClient _http = AuthenticatedHttpClient(http.Client());

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  ChatWsState _wsState = ChatWsState.disconnected;
  int? _activeChatId; // chat actualmente suscrito (null = modo ligero)
  int? _pendingSubscribeId; // subscribe pendiente mientras conecta
  bool _inBackground = false;

  int _reconnectAttempts = 0;
  static const int _maxReconnectAttempts = 8;
  Timer? _reconnectTimer;

  ChatService() {
    WidgetsBinding.instance.addObserver(this);
  }

  final List<ConversacionModel> _conversaciones = [];
  bool _loadingConversaciones = false;
  bool _hasMoreConversaciones = false;
  int _conversacionesPage = 1;
  int _unreadTotal = 0;

  final List<MensajeModel> _mensajes = [];
  bool _loadingMensajes = false;
  bool _hasMoreMensajes = false;
  int _mensajesPage = 1;
  int? _mensajesTotalPages;
  // Cuenta envíos en vuelo en vez de un solo bool: los envíos pueden
  // solaparse y un bool compartido limpiaba el estado de otro pendiente.
  int _pendingSendCount = 0;
  String? _sendError;
  // Cola FIFO de callbacks "confirmado" para envíos por WS: sin id de
  // correlación, 'message_sent' resuelve el más antiguo de la cola.
  final List<void Function()> _pendingAckQueue = [];

  void _ackOldestPendingSend() {
    if (_pendingAckQueue.isNotEmpty) {
      _pendingAckQueue.removeAt(0)();
    }
    if (_pendingSendCount > 0) _pendingSendCount--;
  }

  // Callback para mostrar notificación local (inyectado desde bootstrap).
  // dedupKey identifica el mensaje real (no la entrega): WS y FCM pueden
  // traer el mismo mensaje casi al mismo tiempo con la app en foreground,
  // y el receptor decide si ya lo mostró (ver TICKET-12).
  Future<void> Function({
    required String title,
    required String body,
    int? conversacionId,
    String? dedupKey,
  })?
  _showNotifFn;

  /// Eventos del ciclo del pedido que llegan por el mismo WS del chat --
  /// es el único socket que la app mantiene abierto.
  void Function(Map<String, dynamic> evento)? _onPedidoActualizadoFn;
  void Function(Map<String, dynamic> evento)? _onNotificacionNuevaFn;

  ChatWsState get wsState => _wsState;
  bool get isConnected => _wsState == ChatWsState.connected;
  int? get activeChatId => _activeChatId;

  List<ConversacionModel> get conversaciones =>
      List.unmodifiable(_conversaciones);
  bool get loadingConversaciones => _loadingConversaciones;
  bool get hasMoreConversaciones => _hasMoreConversaciones;
  int get unreadTotal => _unreadTotal;

  List<MensajeModel> get mensajes => List.unmodifiable(_mensajes);
  bool get loadingMensajes => _loadingMensajes;
  bool get hasMoreMensajes => _hasMoreMensajes;
  bool get sending => _pendingSendCount > 0;
  String? get sendError => _sendError;

  void setShowNotificationFn(
    Future<void> Function({
      required String title,
      required String body,
      int? conversacionId,
      String? dedupKey,
    })
    fn,
  ) {
    _showNotifFn = fn;
  }

  void setOnPedidoActualizado(void Function(Map<String, dynamic> evento) fn) {
    _onPedidoActualizadoFn = fn;
  }

  void setOnNotificacionNueva(void Function(Map<String, dynamic> evento) fn) {
    _onNotificacionNuevaFn = fn;
  }

  /// Conecta el WS en modo ligero (solo recibir notificaciones de eventos).
  Future<void> connect() async {
    if (_wsState != ChatWsState.disconnected) return;
    final token = SessionService().accessToken;
    if (token == null) return;

    _wsState = ChatWsState.connecting;
    notifyListeners();

    try {
      final wsUrl = _buildWsUrl();
      // IOWebSocketChannel permite enviar el token como header Authorization,
      // evitando exponerlo en la URL y satisfaciendo la validación del backend.
      _channel = IOWebSocketChannel.connect(
        Uri.parse(wsUrl),
        headers: {'Authorization': 'Bearer $token'},
      );

      // Esperar el handshake real antes de marcar como conectado.
      // Sin esto, connected se pone aunque el servidor rechace la conexión.
      // Con timeout: sin él, un socket suspendido a medio handshake (OS
      // matando la conexión en background/cambio de red sin emitir error)
      // dejaba _wsState pegado en "connecting" para siempre -- ni el catch
      // de abajo corría, ni _onAppForeground() reintentaba nunca más,
      // porque su guard exige _wsState == disconnected.
      await _channel!.ready.timeout(const Duration(seconds: 10));

      _sub = _channel!.stream.listen(
        _onWsMessage,
        onError: _onWsError,
        onDone: _onWsDone,
        cancelOnError: false,
      );
      _wsState = ChatWsState.connected;
      _reconnectAttempts = 0;
      notifyListeners();
      debugPrint('[ChatService] WS conectado (modo ligero)');

      // Suscribir al chat pendiente si existía cuando se llamó subscribeToChat
      // antes de que la conexión estuviera lista.
      if (_pendingSubscribeId != null) {
        _doSubscribe(_pendingSubscribeId!);
        _pendingSubscribeId = null;
      }
    } catch (e) {
      debugPrint('[ChatService] WS connect error: $e');
      _channel?.sink.close();
      _channel = null;
      _wsState = ChatWsState.disconnected;
      notifyListeners();
      _scheduleReconnect();
    }
  }

  /// Suscribe al chat específico (modo activo).
  void subscribeToChat(int conversacionId) {
    if (!isConnected) {
      // Guardar el ID para suscribir en cuanto la conexión esté lista,
      // tanto si está desconectado como si ya está conectando.
      _pendingSubscribeId = conversacionId;
      if (_wsState == ChatWsState.disconnected) connect();
      return;
    }
    _doSubscribe(conversacionId);
  }

  void _doSubscribe(int conversacionId) {
    _activeChatId = conversacionId;
    _sendWs({'type': 'subscribe', 'conversacion_id': conversacionId});
    notifyListeners();
    debugPrint('[ChatService] Suscrito a chat $conversacionId');
  }

  /// Desuscribe del chat activo (vuelve a modo ligero). Sin notifyListeners():
  /// su único llamador es dispose(), que corre con el árbol bloqueado.
  void unsubscribeFromChat() {
    _pendingSubscribeId = null;
    if (_activeChatId == null) return;
    _sendWs({'type': 'unsubscribe'});
    _activeChatId = null;
  }

  void disconnect() {
    _reconnectTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
    _sub = null;
    _activeChatId = null;
    _pendingSubscribeId = null;
    _wsState = ChatWsState.disconnected;
    notifyListeners();
  }

  void _sendWs(Map<String, dynamic> payload) {
    if (_channel == null || _wsState != ChatWsState.connected) return;
    try {
      _channel!.sink.add(jsonEncode(payload));
    } catch (e) {
      debugPrint('[ChatService] WS send error: $e');
    }
  }

  void _onWsMessage(dynamic raw) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = data['type'] as String?;

    switch (type) {
      case 'pong':
        break;

      case 'subscribed':
        debugPrint(
          '[ChatService] WS subscribed conv=${data['conversacion_id']}',
        );
        break;

      case 'new_message':
        // Estamos dentro del chat activo → agregar al hilo
        final msgJson = data['mensaje'] as Map<String, dynamic>?;
        if (msgJson == null) break;
        final msg = MensajeModel.fromJson(msgJson);
        final convId = data['conversacion_id'] as int?;
        if (convId == _activeChatId) {
          _mensajes.add(msg);
          // Marcar leído automáticamente
          markRead(convId!);
          notifyListeners();
        } else {
          // No estamos en ese chat → actualizar badge + preview + orden.
          // El backend debería mandar 'chat_notification' en este caso (ver
          // ChatConnectionManager.is_watching_chat), pero ese estado puede
          // desincronizarse (reconexión, carrera de subscribe/unsubscribe)
          // -- sin este aviso, un 'new_message' desincronizado quedaba
          // completamente silencioso, sin banner.
          _applyIncomingMessagePreview(convId, msg);
          final convIdx = _conversaciones.indexWhere((c) => c.id == convId);
          final senderName = convIdx >= 0
              ? _conversaciones[convIdx].nombreInterlocutor
              : 'Mensaje nuevo';
          _showNotifFn?.call(
            title: senderName,
            body: msg.previewText,
            conversacionId: convId,
            dedupKey: 'mensaje_${msg.id}',
          );
          notifyListeners();
        }

      case 'message_sent':
        // Confirmación de mensaje enviado por nosotros (eco)
        final msgJson = data['mensaje'] as Map<String, dynamic>?;
        if (msgJson == null) break;
        // Reemplazar mensaje temporal si existe, o simplemente agregar
        final msg = MensajeModel.fromJson(msgJson);
        if (msg.tieneImagen && _imagenesSinConfirmar.isNotEmpty) {
          _imagenesLocales[msg.id] = _imagenesSinConfirmar.removeAt(0);
        }
        final idx = _mensajes.indexWhere((m) => m.id == msg.id);
        if (idx >= 0) {
          _mensajes[idx] = msg;
        } else {
          _mensajes.add(msg);
        }
        _ackOldestPendingSend();
        _sendError = null;
        notifyListeners();

      case 'call_message_updated':
        // El backend actualizó el estado de un mensaje CALL (rechazada, completada, etc.)
        final msgJson = data['mensaje'] as Map<String, dynamic>?;
        if (msgJson == null) break;
        final msg = MensajeModel.fromJson(msgJson);
        final convId = data['conversacion_id'] as int?;
        final idx = _mensajes.indexWhere((m) => m.id == msg.id);
        if (idx >= 0) {
          // Mensaje ya cargado: actualizar en sitio
          _mensajes[idx] = msg;
          notifyListeners();
        } else if (convId == _activeChatId && convId != null) {
          // Estamos en el chat pero el mensaje no estaba en lista → recargar
          fetchMensajes(convId, reset: true);
        }

      case 'chat_notification':
        // App abierta pero en otra pantalla → notificación local
        final convId = data['conversacion_id'] as int?;
        final preview = data['preview'] as String? ?? '';
        final senderName = data['sender_name'] as String? ?? 'Mensaje nuevo';
        final solicitudTitulo = data['solicitud_titulo'] as String?;
        final notifTitle = solicitudTitulo != null
            ? '$senderName · $solicitudTitulo'
            : senderName;
        final notifyMsgJson = data['mensaje'] as Map<String, dynamic>?;
        final notifyMsg = notifyMsgJson != null
            ? MensajeModel.fromJson(notifyMsgJson)
            : null;
        _applyIncomingMessagePreview(convId, notifyMsg);
        _showNotifFn?.call(
          title: notifTitle,
          body: preview,
          conversacionId: convId,
          dedupKey: notifyMsg != null ? 'mensaje_${notifyMsg.id}' : null,
        );
        notifyListeners();

      case 'pedido_actualizado':
        _onPedidoActualizadoFn?.call(data);

      case 'notificacion_nueva':
        _onNotificacionNuevaFn?.call(data);

      case 'error':
        final code = data['code'] as String? ?? 'UNKNOWN';
        final message = data['message'] as String? ?? 'Error desconocido';
        debugPrint('[ChatService] WS error $code: $message');
        if (code == '429') {
          _ackOldestPendingSend();
          _sendError = message;
          notifyListeners();
        }
    }
  }

  void _onWsError(dynamic error) {
    debugPrint('[ChatService] WS error: $error');
    _wsState = ChatWsState.disconnected;
    notifyListeners();
    _scheduleReconnect();
  }

  void _onWsDone() {
    debugPrint('[ChatService] WS cerrado');
    _wsState = ChatWsState.disconnected;
    notifyListeners();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_inBackground) return;
    if (_reconnectAttempts >= _maxReconnectAttempts) return;
    if (!SessionService().isAuthenticated) return;
    _reconnectTimer?.cancel();
    final delay = Duration(seconds: _backoffSeconds(_reconnectAttempts));
    _reconnectAttempts++;
    debugPrint('[ChatService] Reconectando en ${delay.inSeconds}s...');
    _reconnectTimer = Timer(delay, () async {
      if (_wsState == ChatWsState.disconnected) {
        await connect();
        // Re-suscribir al chat activo si había uno
        if (isConnected && _activeChatId != null) {
          _doSubscribe(_activeChatId!);
        }
      }
    });
  }

  int _backoffSeconds(int attempt) {
    // Backoff exponencial: 2, 4, 8, 16, 30, 30, 30, 30
    final base = 2 << attempt;
    return base.clamp(2, 30);
  }

  /// Envía un mensaje de texto. Usa WS si está conectado; REST como fallback.
  Future<void> sendMessage(int conversacionId, String contenido) async {
    if (contenido.trim().isEmpty) return;
    _pendingSendCount++;
    _sendError = null;
    notifyListeners();

    if (isConnected) {
      var acked = false;
      void ackCallback() => acked = true;
      _pendingAckQueue.add(ackCallback);

      _sendWs({
        'type': 'send_message',
        'conversacion_id': conversacionId,
        'contenido': contenido.trim(),
        'tipo_contenido': 'TEXT',
      });
      // La confirmación llegará via 'message_sent' event.
      // Si no llega en 5s → fallback REST
      Timer(const Duration(seconds: 5), () {
        if (!acked) {
          _pendingAckQueue.remove(ackCallback);
          _sendViaRest(conversacionId, contenido);
        }
      });
    } else {
      await _sendViaRest(conversacionId, contenido);
    }
  }

  /// Envía una imagen. Usa WS si está conectado; REST como fallback.
  Future<void> sendImageMessage(
    int conversacionId,
    Uint8List imageBytes, {
    String? caption,
  }) async {
    _pendingSendCount++;
    _sendError = null;
    notifyListeners();

    // Backstop contra el techo del servidor: quien llama ya debería haber
    // pasado por ImageCompressionService. El número sale de la política.
    if (imageBytes.length > ImagePreset.catalogo.maximoBytes) {
      _sendError = 'Esa imagen es demasiado pesada. Elige otra.';
      if (_pendingSendCount > 0) _pendingSendCount--;
      notifyListeners();
      return;
    }

    final base64Str = base64Encode(imageBytes);

    final payload = <String, dynamic>{
      'type': 'send_message',
      'conversacion_id': conversacionId,
      'tipo_contenido': 'IMAGE',
      'imagen_base64': base64Str,
    };
    if (caption != null && caption.trim().isNotEmpty) {
      payload['contenido'] = caption.trim();
    }

    if (isConnected) {
      var acked = false;
      void ackCallback() => acked = true;
      _pendingAckQueue.add(ackCallback);
      _imagenesSinConfirmar.add(imageBytes);

      _sendWs(payload);
      Timer(const Duration(seconds: 8), () {
        if (!acked) {
          _pendingAckQueue.remove(ackCallback);
          _imagenesSinConfirmar.remove(imageBytes);
          _sendImageViaRest(conversacionId, imageBytes, base64Str, caption);
        }
      });
    } else {
      await _sendImageViaRest(conversacionId, imageBytes, base64Str, caption);
    }
  }

  /// Bytes que ya tenemos en memoria de fotos recién enviadas -- sin esto
  /// el remitente volvería a bajar la misma imagen del servidor.
  final Map<int, Uint8List> _imagenesLocales = {};

  /// Fotos enviadas a la espera de que el servidor confirme su id -- cola
  /// porque se confirman en orden, igual que [_pendingAckQueue].
  final List<Uint8List> _imagenesSinConfirmar = [];

  /// Imagen de un mensaje. Devuelve null si no se pudo traer, para que la
  /// burbuja muestre su estado de error en vez de romper el chat.
  Future<Uint8List?> imagenDeMensaje(int mensajeId) async {
    final local = _imagenesLocales[mensajeId];
    if (local != null) return local;
    try {
      final bytes = await fetchImageBytes(
        _http,
        Uri.parse('${ApiConfig.apiBaseUrl}/chat/mensajes/$mensajeId/imagen'),
      );
      _imagenesLocales[mensajeId] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendImageViaRest(
    int conversacionId,
    Uint8List imageBytes,
    String base64Str,
    String? caption,
  ) async {
    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones/$conversacionId/mensajes',
      );
      final body = <String, dynamic>{
        'tipo_contenido': 'IMAGE',
        'imagen_base64': base64Str,
      };
      if (caption != null && caption.trim().isNotEmpty) {
        body['contenido'] = caption.trim();
      }
      final res = await _http.post(url, body: jsonEncode(body));
      if (res.statusCode == 201) {
        final msg = MensajeModel.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
        _imagenesLocales[msg.id] = imageBytes;
        _mensajes.add(msg);
        if (_pendingSendCount > 0) _pendingSendCount--;
        _sendError = null;
      } else {
        final bd = jsonDecode(res.body) as Map<String, dynamic>?;
        _sendError = bd?['detail']?.toString() ?? 'Error al enviar imagen';
        if (_pendingSendCount > 0) _pendingSendCount--;
      }
    } catch (e) {
      _sendError = 'Error de conexión al enviar imagen';
      if (_pendingSendCount > 0) _pendingSendCount--;
    }
    notifyListeners();
  }

  Future<void> _sendViaRest(int conversacionId, String contenido) async {
    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones/$conversacionId/mensajes',
      );
      final res = await _http.post(
        url,
        body: jsonEncode({
          'contenido': contenido.trim(),
          'tipo_contenido': 'TEXT',
        }),
      );
      if (res.statusCode == 201) {
        final msg = MensajeModel.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
        _mensajes.add(msg);
        if (_pendingSendCount > 0) _pendingSendCount--;
        _sendError = null;
      } else {
        final body = jsonDecode(res.body) as Map<String, dynamic>?;
        _sendError = body?['detail']?.toString() ?? 'Error al enviar mensaje';
        if (_pendingSendCount > 0) _pendingSendCount--;
      }
    } catch (e) {
      _sendError = 'Error de conexión';
      if (_pendingSendCount > 0) _pendingSendCount--;
    }
    notifyListeners();
  }

  void markRead(int conversacionId) {
    // Optimistic: reset unread count para esta conversación
    final idx = _conversaciones.indexWhere((c) => c.id == conversacionId);
    final previousUnreadCount = idx >= 0 ? _conversaciones[idx].unreadCount : 0;
    if (idx >= 0 && previousUnreadCount > 0) {
      _unreadTotal = (_unreadTotal - previousUnreadCount).clamp(
        0,
        _unreadTotal,
      );
      _conversaciones[idx] = _conversaciones[idx].copyWith(unreadCount: 0);
      notifyListeners();
    }

    if (isConnected) {
      _sendWs({'type': 'mark_read', 'conversacion_id': conversacionId});
    } else {
      _markReadRest(conversacionId, previousUnreadCount);
    }
  }

  Future<void> _markReadRest(
    int conversacionId,
    int previousUnreadCount,
  ) async {
    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones/$conversacionId/read',
      );
      final res = await _http.post(url);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}');
      }
    } catch (_) {
      // El backend no confirmó el "marcar leído": revertir el contador
      // optimista en vez de dejarlo desincronizado.
      final idx = _conversaciones.indexWhere((c) => c.id == conversacionId);
      if (idx >= 0) {
        _unreadTotal += previousUnreadCount;
        _conversaciones[idx] = _conversaciones[idx].copyWith(
          unreadCount: previousUnreadCount,
        );
        notifyListeners();
      }
    }
  }

  static const _cacheKeyConversaciones = 'chat_conversaciones_p1';

  /// `silent`: refresco de fondo -- no pisa la lista visible ni activa el
  /// loading hasta que llega la respuesta, para no parpadear.
  Future<void> fetchConversaciones({
    bool reset = false,
    bool silent = false,
  }) async {
    if (_loadingConversaciones) return;
    if (reset) {
      _conversacionesPage = 1;
      if (!silent) {
        _conversaciones.clear();

        // Cargar caché inmediatamente para mostrar mientras llega la red
        _loadFromCache();
      }
    }
    if (!silent) {
      _loadingConversaciones = true;
      notifyListeners();
    }

    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones'
        '?page=$_conversacionesPage&limit=20',
      );
      final res = await _http.get(url);
      if (res.statusCode == 200) {
        final rawBody = res.body;
        final paged = PaginatedConversacionesResponse.fromJson(
          jsonDecode(rawBody) as Map<String, dynamic>,
        );
        if (reset) _conversaciones.clear();
        _conversaciones.addAll(paged.items);
        _unreadTotal = paged.unreadTotal;
        _hasMoreConversaciones = _conversacionesPage < paged.totalPages;
        _conversacionesPage++;

        // Persistir primera página en caché (TTL 30 min)
        if (reset || _conversacionesPage == 2) {
          CacheService.putWithTtl(
            _cacheKeyConversaciones,
            rawBody,
            ttl: const Duration(minutes: 30),
          );
        }
      }
    } catch (e) {
      debugPrint('[ChatService] fetchConversaciones error: $e');
    } finally {
      _loadingConversaciones = false;
      notifyListeners();
    }
  }

  /// Busca la conversación asociada a una oferta específica, con un límite
  /// alto para encontrarla aunque no esté en la primera página.
  Future<ConversacionModel?> getConversacionByOfertaId(int ofertaId) async {
    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones?page=1&limit=100',
      );
      final res = await _http.get(url);
      if (res.statusCode == 200) {
        final paged = PaginatedConversacionesResponse.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
        return paged.items.where((c) => c.ofertaId == ofertaId).firstOrNull;
      }
    } catch (e) {
      debugPrint('[ChatService] getConversacionByOfertaId error: $e');
    }
    return null;
  }

  void _loadFromCache() {
    try {
      final cached = CacheService.getIfFresh(_cacheKeyConversaciones);
      if (cached == null) return;
      final paged = PaginatedConversacionesResponse.fromJson(
        jsonDecode(cached) as Map<String, dynamic>,
      );
      _conversaciones.clear();
      _conversaciones.addAll(paged.items);
      _unreadTotal = paged.unreadTotal;
      notifyListeners();
    } catch (_) {
      // Si el caché está corrupto, simplemente ignorarlo
    }
  }

  /// Crea o recupera la conversación con un proveedor para una oferta.
  /// Solo el cliente puede llamar esto.
  Future<ConversacionModel?> getOrCreateConversacion({
    required int ofertaId,
    required int proveedorId,
  }) async {
    try {
      final url = Uri.parse('${ApiConfig.apiBaseUrl}/chat/conversaciones');
      final res = await _http.post(
        url,
        body: jsonEncode({'oferta_id': ofertaId, 'proveedor_id': proveedorId}),
      );
      if (res.statusCode == 201 || res.statusCode == 200) {
        final conv = ConversacionModel.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
        // Insertar en lista local si no existe
        final idx = _conversaciones.indexWhere((c) => c.id == conv.id);
        if (idx < 0) {
          _conversaciones.insert(0, conv);
          notifyListeners();
        }
        return conv;
      }
    } catch (e) {
      debugPrint('[ChatService] getOrCreateConversacion error: $e');
    }
    return null;
  }

  Future<ConversacionModel?> fetchConversacion(int conversacionId) async {
    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones/$conversacionId',
      );
      final res = await _http.get(url);
      if (res.statusCode == 200) {
        return ConversacionModel.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
      }
    } catch (e) {
      debugPrint('[ChatService] fetchConversacion error: $e');
    }
    return null;
  }

  /// Obtiene `proveedor_usuario_id` fresco desde el backend para una conversación.
  /// Usar cuando el campo llegó null desde caché desactualizado.
  Future<int?> fetchProveedorUsuarioId(int conversacionId) async {
    final conv = await fetchConversacion(conversacionId);
    return conv?.proveedorUsuarioId;
  }

  Future<void> fetchMensajes(int conversacionId, {bool reset = false}) async {
    if (_loadingMensajes) return;
    if (reset) {
      _mensajesPage = 1;
      _mensajes.clear();
      _mensajesTotalPages = null;
    }
    if (_mensajesTotalPages != null && _mensajesPage > _mensajesTotalPages!) {
      return;
    }
    _loadingMensajes = true;
    notifyListeners();

    try {
      final url = Uri.parse(
        '${ApiConfig.apiBaseUrl}/chat/conversaciones/$conversacionId/mensajes'
        '?page=$_mensajesPage&limit=50',
      );
      final res = await _http.get(url);
      if (res.statusCode == 200) {
        final paged = PaginatedMensajesResponse.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
        // No repetir el clear(): un 'new_message' por WS pudo llegar
        // mientras la petición estaba en vuelo; evitamos duplicados por id.
        final newItems = reset
            ? paged.items
                  .where((m) => !_mensajes.any((e) => e.id == m.id))
                  .toList()
            : paged.items;

        _mensajes.insertAll(0, newItems);
        _mensajesTotalPages = paged.totalPages;
        _hasMoreMensajes = _mensajesPage < paged.totalPages;
        _mensajesPage++;
      }
    } catch (e) {
      debugPrint('[ChatService] fetchMensajes error: $e');
    } finally {
      _loadingMensajes = false;
      notifyListeners();
    }
  }

  void clearActiveChat() {
    _mensajes.clear();
    _mensajesPage = 1;
    _mensajesTotalPages = null;
    _hasMoreMensajes = false;
    _pendingSendCount = 0;
    _pendingAckQueue.clear();
    _sendError = null;
  }

  Future<void> fetchUnreadCount() async {
    try {
      final url = Uri.parse('${ApiConfig.apiBaseUrl}/chat/unread-count');
      final res = await _http.get(url);
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        _unreadTotal = body['unread_count'] as int? ?? 0;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Llamar desde el handler FCM cuando type == 'CHAT_MESSAGE'.
  void handleChatPush(Map<String, dynamic> data) {
    final convIdStr = data['conversacion_id'] as String?;
    final convId = int.tryParse(convIdStr ?? '');
    final senderName = data['sender_name'] as String? ?? 'Mensaje nuevo';
    final preview = data['preview'] as String? ?? '';

    _applyIncomingMessagePreview(
      convId,
      _mensajePreviewFromPushData(data, convId),
    );
    final mensajeId = data['mensaje_id'] as String?;
    _showNotifFn?.call(
      title: senderName,
      body: preview,
      conversacionId: convId,
      dedupKey: mensajeId != null ? 'mensaje_$mensajeId' : null,
    );
    notifyListeners();
  }

  /// Construye un `MensajeModel` liviano del payload FCM data-only -- solo
  /// lo necesario para el preview/orden de la lista, no el mensaje completo.
  MensajeModel? _mensajePreviewFromPushData(
    Map<String, dynamic> data,
    int? conversacionId,
  ) {
    final id = int.tryParse(data['mensaje_id'] as String? ?? '');
    if (id == null) return null;
    final enviadoAtStr = data['enviado_at'] as String?;
    return MensajeModel(
      id: id,
      conversacionId: conversacionId ?? 0,
      remitenteTipo: 'CLIENTE',
      remitenteId: 0,
      contenido: data['preview'] as String?,
      tipoContenido: data['tipo_contenido'] as String? ?? 'TEXT',
      enviadoAt: (enviadoAtStr != null && enviadoAtStr.isNotEmpty)
          ? DateTime.tryParse(enviadoAtStr)
          : null,
    );
  }

  String _buildWsUrl() {
    var base = ApiConfig.apiBaseUrl;
    if (base.startsWith('https://')) {
      base = 'wss://${base.substring(8)}';
    } else if (base.startsWith('http://')) {
      base = 'ws://${base.substring(7)}';
    }
    return '$base/chat/ws';
  }

  /// Actualiza badge, `ultimoMensaje`/`updatedAt` y reordena al tope ante
  /// un mensaje entrante que no vimos en vivo (WS o push FCM).
  void _applyIncomingMessagePreview(int? conversacionId, MensajeModel? msg) {
    _unreadTotal++;
    if (conversacionId == null) return;
    final idx = _conversaciones.indexWhere((c) => c.id == conversacionId);
    if (idx < 0) return;
    final updated = _conversaciones[idx].copyWith(
      unreadCount: _conversaciones[idx].unreadCount + 1,
      ultimoMensaje: msg,
      updatedAt: msg?.enviadoAt,
    );
    _conversaciones.removeAt(idx);
    _conversaciones.insert(0, updated);
  }

  // Se desconecta el WS al pasar a background para forzar que los mensajes
  // nuevos lleguen por FCM en vez de quedar esperando en un socket dormido.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _onAppBackground();
    } else if (state == AppLifecycleState.resumed) {
      _onAppForeground();
    }
  }

  void _onAppBackground() {
    _inBackground = true;
    _reconnectTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
    _sub = null;
    _wsState = ChatWsState.disconnected;
    debugPrint('[ChatService] WS desconectado (app en background)');
  }

  void _onAppForeground() async {
    _inBackground = false;
    if (!SessionService().isAuthenticated) return;
    // El badge se mueve de forma optimista y el isolate de background no
    // puede tocarlo, así que se reconcilia con el servidor en cada foreground.
    unawaited(fetchUnreadCount());
    if (_wsState != ChatWsState.disconnected) return;
    _reconnectAttempts = 0;
    // _onAppBackground() tira la conexión pero no limpia _activeChatId --
    // si había un chat abierto, hay que volver a suscribirse acá.
    final chatToResubscribe = _activeChatId;
    await connect();
    if (isConnected && chatToResubscribe != null) {
      _doSubscribe(chatToResubscribe);
      // Mientras el WS estuvo caído, un mensaje entrante solo llegó por
      // FCM (no toca `_mensajes`) -- sin este refetch, queda invisible.
      await fetchMensajes(chatToResubscribe, reset: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    disconnect();
    super.dispose();
  }
}
