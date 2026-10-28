import 'dart:async';
import 'dart:convert';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/llamada_model.dart';
import 'package:tienda_bolsillo/service/permission_service.dart';

/// Estado observable global de la llamada (Provider en el MaterialApp root).
/// Lifecycle: idle → calling → ringing → connecting → active | rejected/timeout/ended.
class CallService extends ChangeNotifier with WidgetsBindingObserver {
  // Estado
  CallState _state = CallState.idle;
  ActiveCallInfo? _callInfo;
  int? _remoteUid;

  // Controles de audio/video: micrófono activo, cámara apagada por defecto
  bool _isMuted = false;
  bool _isCameraOn = false;
  bool _isSpeakerOn = false;

  // Estado de video remoto (false = cámara apagada en el otro extremo)
  bool _remoteVideoOn = true;

  // True mientras ActiveCallScreen está montada (para ocultar el call bar overlay)
  bool _activeScreenOpen = false;

  // Flag: IncomingCallScreen debe aceptar automáticamente al montarse
  bool _pendingAutoAccept = false;

  // Momento en que la llamada pasó a estado active (para cronómetro persistente)
  DateTime? _callStartTime;

  // Motor Agora (vive mientras la llamada esté activa)
  RtcEngine? _engine;

  RtcEngine? get engine => _engine;

  // WS de señalización
  WebSocketChannel? _callChannel;
  StreamSubscription<dynamic>? _callChannelSub;
  Timer? _pingTimer;

  // Reconexión con backoff exponencial
  int _wsReconnectAttempts = 0;
  static const List<int> _wsReconnectDelays = [2, 4, 8, 16, 30];
  Timer? _reconnectTimer;

  // Gracia local: si el WS no reconecta en este tiempo, terminar la llamada.
  // Debe ser > grace period del servidor (20s) para no competir con el broadcast call_ended.
  Timer? _connectionIssueTimer;
  static const int _connectionIssueTimeoutSeconds = 30;

  // Timeout por intento de conexión: detecta canales TCP stalled antes de que el OS los cierre.
  Timer? _connectAttemptTimer;
  static const int _connectAttemptTimeoutSeconds = 8;

  // True mientras se está estableciendo la conexión (previene múltiples pulsaciones)
  bool _isInitiating = false;

  // True mientras acceptCall() tiene una petición en vuelo (previene doble
  // toque de "Aceptar").
  bool _isAccepting = false;

  // True cuando nuestro propio WS se desconectó y se está intentando reconectar
  bool _hasConnectionIssue = false;

  // True cuando el WS del otro participante se desconectó (recibimos peer_disconnected)
  bool _peerHasConnectionIssue = false;

  // True tras el primer cierre por 4004 (protocol_version_mismatch) —
  // evita reintentar la renovación de sesión más de una vez.
  bool _triedTokenRefreshOnProtocolMismatch = false;

  final http.Client _http = AuthenticatedHttpClient(http.Client());
  final String _baseUrl = '${ApiConfig.apiBaseUrl}/streaming';

  CallService() {
    WidgetsBinding.instance.addObserver(this);
  }

  // Getters
  CallState get state => _state;
  ActiveCallInfo? get callInfo => _callInfo;
  int? get remoteUid => _remoteUid;
  bool get isMuted => _isMuted;
  bool get isCameraOn => _isCameraOn;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get remoteVideoOn => _remoteVideoOn;
  bool get activeScreenOpen => _activeScreenOpen;
  DateTime? get callStartTime => _callStartTime;
  bool get isInitiating => _isInitiating;
  bool get hasConnectionIssue => _hasConnectionIssue;
  bool get peerHasConnectionIssue => _peerHasConnectionIssue;
  bool get isInCall =>
      _state == CallState.active || _state == CallState.connecting;
  bool get hasActiveCall =>
      _isInitiating ||
      (_state != CallState.idle &&
          _state != CallState.ended &&
          _state != CallState.rejected &&
          _state != CallState.timeout);

  /// [onReady] se llama cuando el estado ya es `calling`, antes de que la
  /// REST responda; úsalo para navegar a `ActiveCallScreen` de inmediato.
  Future<void> initiateCall({
    required int proveedorUsuarioId,
    required String proveedorName,
    int? conversacionId,
    VoidCallback? onReady,
  }) async {
    if (hasActiveCall) {
      throw Exception('Ya hay una llamada activa');
    }

    // Marcar como iniciando ANTES del await: bloquea sincrónicamente un
    // doble toque que llegue antes de que el permiso resuelva y de que la
    // UI se redibuje deshabilitada (evita pedir permisos dos veces en paralelo).
    _isInitiating = true;
    notifyListeners();

    try {
      final granted = await PermissionService.requestCallPermissions(
        video: true,
      );
      if (!granted) throw Exception('Permisos de micrófono/cámara denegados');
    } catch (e) {
      _isInitiating = false;
      notifyListeners();
      rethrow;
    }

    // Estado optimista: mostrar pantalla de espera ANTES de que responda el servidor.
    _callInfo = ActiveCallInfo(
      callId: '',
      remoteName: _sanitizeRemoteName(proveedorName),
      isIncoming: false,
    );
    _setState(CallState.calling);
    onReady?.call(); // ← navegación inmediata al llamador

    try {
      final queryParams = <String, String>{
        'proveedor_usuario_id': proveedorUsuarioId.toString(),
      };
      if (conversacionId != null) {
        queryParams['conversacion_id'] = conversacionId.toString();
      }
      final uri = Uri.parse(
        '$_baseUrl/call/initiate',
      ).replace(queryParameters: queryParams);

      final response = await _http.post(uri);
      if (response.statusCode != 201) {
        final body = json.decode(response.body);
        throw Exception(body['detail'] ?? 'Error al iniciar llamada');
      }

      final data = InitiateCallResponse.fromJson(json.decode(response.body));
      _callInfo = _callInfo!.copyWith(callId: data.callId);
      _connectCallWs(data.callId);
      _isInitiating = false;
      notifyListeners();
      await WakelockPlus.enable();
    } catch (e) {
      _isInitiating = false;
      _reset();
      rethrow;
    }
  }

  void handleIncomingCall(Map<String, dynamic> data) {
    if (hasActiveCall) {
      // Ya en llamada: notificar sin cambiar estado
      debugPrint('[CallService] incoming_call ignorado: ya en llamada');
      return;
    }
    final payload = IncomingCallPayload.fromFcm(data);
    _callInfo = ActiveCallInfo(
      callId: payload.callId,
      remoteName: _sanitizeRemoteName(payload.callerName),
      isIncoming: true,
      dispositivoId: payload.dispositivoId,
    );
    _connectCallWs(payload.callId);
    _setState(CallState.ringing);
  }

  // [PROVEEDOR] Aceptar llamada entrante
  Future<void> acceptCall() async {
    if (_state != CallState.ringing || _callInfo == null || _isAccepting) {
      return;
    }
    _isAccepting = true;

    try {
      final granted = await PermissionService.requestCallPermissions(
        video: true,
      );
      if (!granted) throw Exception('Permisos denegados');

      await WakelockPlus.enable();

      final uri = Uri.parse('$_baseUrl/call/${_callInfo!.callId}/accept')
          .replace(
            queryParameters: {
              'dispositivo_id': _callInfo!.dispositivoId.toString(),
            },
          );

      // El estado sigue en `ringing` hasta confirmación del backend: si
      // cambiara antes, un fallo se lanzaría hacia un contexto ya cerrado.
      final response = await _http.post(uri);
      if (response.statusCode == 409) {
        _reset();
        throw Exception('La llamada ya no está disponible');
      }
      if (response.statusCode != 200) {
        _reset();
        String? detail;
        try {
          detail = (json.decode(response.body) as Map)['detail'] as String?;
        } catch (_) {
          // body no es JSON o no tiene 'detail'; se usa el mensaje genérico
        }
        debugPrint(
          '[CallService] acceptCall error: status=${response.statusCode} body=${response.body}',
        );
        throw Exception(detail ?? 'Error al aceptar llamada');
      }

      final tokenData = CallTokenResponse.fromJson(json.decode(response.body));
      _callInfo = _callInfo!.copyWith(
        channel: tokenData.channel,
        token: tokenData.token,
        appId: tokenData.appId,
        myUid: tokenData.uid,
      );

      _setState(CallState.connecting);
      await _joinAgoraChannel();
    } finally {
      _isAccepting = false;
    }
  }

  // [PROVEEDOR] Rechazar llamada
  Future<void> rejectCall() async {
    if (_callInfo == null) return;
    final callId = _callInfo!.callId;

    _reset(); // limpiar estado local antes de la petición

    try {
      await _http.post(Uri.parse('$_baseUrl/call/$callId/reject'));
    } catch (_) {
      // Ignorar errores de red al rechazar
    }
  }

  // [FCM] Proveedor: llamada aceptada en otro dispositivo
  void handleCallAcceptedElsewhere(Map<String, dynamic> data) {
    if (_callInfo?.callId == data['call_id'] && _state == CallState.ringing) {
      _reset();
    }
  }

  // [FCM] Cliente: proveedor aceptó → obtener token y entrar a Agora
  Future<void> handleCallAccepted(Map<String, dynamic> data) async {
    final callId = data['call_id'] as String?;
    if (callId == null || _callInfo?.callId != callId) return;
    if (_state != CallState.calling && _state != CallState.ringing) return;

    _setState(CallState.connecting);

    try {
      final uri = Uri.parse('$_baseUrl/call/$callId/token');
      final response = await _http.get(uri);

      if (response.statusCode != 200) {
        _reset();
        return;
      }

      final tokenData = CallTokenResponse.fromJson(json.decode(response.body));
      _callInfo = _callInfo!.copyWith(
        channel: tokenData.channel,
        token: tokenData.token,
        appId: tokenData.appId,
        myUid: tokenData.uid,
      );

      await _joinAgoraChannel();
    } catch (e) {
      debugPrint('[CallService] handleCallAccepted error: $e');
      _reset();
    }
  }

  // [FCM] Llamada rechazada por el proveedor
  void handleCallRejected(Map<String, dynamic> data) {
    if (_callInfo?.callId == data['call_id'] && !_isTerminalState(_state)) {
      _setState(CallState.rejected);
      _scheduleReset();
    }
  }

  // [FCM] Llamada terminada por la otra parte
  Future<void> handleCallEnded(Map<String, dynamic> data) async {
    if (_callInfo?.callId == data['call_id'] && !_isTerminalState(_state)) {
      await _leaveAgoraChannel();
      _setState(CallState.ended);
      _scheduleReset();
    }
  }

  // [FCM] Timeout — sin respuesta en 30 s
  void handleCallTimeout(Map<String, dynamic> data) {
    if (_callInfo?.callId == data['call_id'] && !_isTerminalState(_state)) {
      _setState(CallState.timeout);
      _scheduleReset();
    }
  }

  // Finalizar llamada activa (el usuario presiona "colgar")
  Future<void> endCall() async {
    if (_callInfo == null) return;
    final callId = _callInfo!.callId;

    await _leaveAgoraChannel();
    // Si la llamada nunca llegó a activa (el cliente colgó antes de que contestaran)
    // se trata como rechazada (rojo). Si ya estaba activa, es finalizada (verde).
    final wasActive = _state == CallState.active;
    _setState(wasActive ? CallState.ended : CallState.rejected);

    try {
      await _http.post(Uri.parse('$_baseUrl/call/$callId/end'));
    } catch (_) {}

    _scheduleReset();
  }

  // Controles de audio/video durante llamada activa
  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    await _engine?.muteLocalAudioStream(_isMuted);
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    _isCameraOn = !_isCameraOn;
    await _engine?.enableLocalVideo(_isCameraOn);
    // Actualizar las opciones del canal para publicar/dejar de publicar el video
    await _engine?.updateChannelMediaOptions(
      ChannelMediaOptions(publishCameraTrack: _isCameraOn),
    );
    if (_isCameraOn) {
      await _engine?.startPreview();
    }
    notifyListeners();
  }

  Future<void> setSpeaker(bool enabled) async {
    _isSpeakerOn = enabled;
    await _engine?.setEnableSpeakerphone(enabled);
    notifyListeners();
  }

  Future<void> flipCamera() async {
    await _engine?.switchCamera();
  }

  /// Llamado por ActiveCallScreen en initState/dispose para controlar el overlay.
  void setActiveScreenOpen(bool v) {
    _activeScreenOpen = v;
    notifyListeners();
  }

  /// Solicita que la próxima IncomingCallScreen montada acepte la llamada
  /// automáticamente (el usuario tocó "Contestar" en la notificación).
  void requestAutoAccept() {
    _pendingAutoAccept = true;
    notifyListeners();
  }

  /// Consume el flag de auto-aceptar — devuelve true una sola vez.
  bool consumePendingAutoAccept() {
    final v = _pendingAutoAccept;
    _pendingAutoAccept = false;
    return v;
  }

  // Agora internals
  Future<void> _joinAgoraChannel() async {
    final info = _callInfo;
    if (info == null || !info.hasAgoraCredentials) return;

    _engine = createAgoraRtcEngine();

    await _engine!.initialize(
      RtcEngineContext(
        appId: info.appId!,
        channelProfile: ChannelProfileType.channelProfileCommunication,
      ),
    );

    _engine!.registerEventHandler(
      RtcEngineEventHandler(
        onJoinChannelSuccess: (connection, elapsed) {
          debugPrint('[Agora] joined channel ${connection.channelId}');
          _callStartTime = DateTime.now();
          _setState(CallState.active);
        },
        onUserJoined: (connection, uid, elapsed) {
          debugPrint('[Agora] remote user joined uid=$uid');
          _remoteUid = uid;
          notifyListeners();
        },
        onUserOffline: (connection, uid, reason) {
          debugPrint('[Agora] remote user offline uid=$uid reason=$reason');
          _remoteUid = null;
          notifyListeners();
        },
        onRemoteVideoStateChanged: (connection, uid, state, reason, elapsed) {
          // stopped(0) o failed(4) → cámara apagada; resto → activa
          _remoteVideoOn =
              state != RemoteVideoState.remoteVideoStateStopped &&
              state != RemoteVideoState.remoteVideoStateFailed;
          notifyListeners();
        },
        onTokenPrivilegeWillExpire: (connection, token) {
          _callChannel?.sink.add(jsonEncode({'type': 'request_token_renewal'}));
        },
        onError: (errorCode, msg) {
          debugPrint('[Agora] error $errorCode: $msg');
        },
      ),
    );

    // Habilitar el módulo de video (necesario para poder activarlo después)
    // pero mantener cámara local apagada al entrar
    await _engine!.enableVideo();
    await _engine!.enableLocalVideo(false);

    await _engine!.joinChannel(
      token: info.token!,
      channelId: info.channel!,
      uid: info.myUid!,
      options: const ChannelMediaOptions(
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        channelProfile: ChannelProfileType.channelProfileCommunication,
        publishCameraTrack: false, // cámara apagada al inicio
        publishMicrophoneTrack: true,
      ),
    );
  }

  Future<void> _leaveAgoraChannel() async {
    // Capturar y limpiar `_engine` ANTES de los await: si una nueva llamada
    // se inicia mientras este método sigue en vuelo, no pisa el motor nuevo.
    final engine = _engine;
    if (engine != null) {
      _engine = null;
      _remoteUid = null;
      await engine.leaveChannel();
      await engine.release();
    }
    await WakelockPlus.disable();
  }

  /// Varias pantallas encadenan `campo1 ?? campo2 ?? 'fallback'`, que solo
  /// protege contra `null`, no cadenas vacías -- se sanea en este único punto.
  String _sanitizeRemoteName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : 'Contacto';
  }

  void _setState(CallState newState) {
    _state = newState;
    notifyListeners();
  }

  void _reset() {
    _disconnectCallWs();
    _leaveAgoraChannel();
    _state = CallState.idle;
    _callInfo = null;
    _remoteUid = null;
    _isMuted = false;
    _isCameraOn = false;
    _isSpeakerOn = false;
    _remoteVideoOn = true;
    _activeScreenOpen = false;
    _pendingAutoAccept = false;
    _callStartTime = null;
    _isInitiating = false;
    _hasConnectionIssue = false;
    _peerHasConnectionIssue = false;
    _triedTokenRefreshOnProtocolMismatch = false;
    notifyListeners();
  }

  /// Espera 3 s y limpia (para mostrar pantalla de resultado brevemente)
  void _scheduleReset() {
    Future.delayed(const Duration(seconds: 3), _reset);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disconnectCallWs();
    _leaveAgoraChannel();
    super.dispose();
  }

  // Lifecycle: recuperar canal WS al volver de background
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _callInfo != null) {
      if (!_isTerminalState(_state) && _callChannel == null) {
        _connectCallWs(_callInfo!.callId);
      }
    }
    // No cerrar WS al pausar: el grace period del servidor maneja desconexiones reales.
  }

  bool _isTerminalState(CallState s) =>
      s == CallState.idle ||
      s == CallState.ended ||
      s == CallState.rejected ||
      s == CallState.timeout;

  // Canal WebSocket de señalización (ciclo de vida corto, por llamada)
  void _connectCallWs(String callId) {
    if (callId.isEmpty || _callChannel != null) return;
    final token = SessionService().accessToken;
    if (token == null) {
      // Token refresh en curso; reintentar en 2s sin contar como intento de backoff
      if (_callInfo != null &&
          !_isTerminalState(_state) &&
          _callChannel == null) {
        Timer(const Duration(seconds: 2), () => _connectCallWs(callId));
      }
      return;
    }
    _callChannel = IOWebSocketChannel.connect(
      Uri.parse(_buildCallWsUrl(callId)),
      headers: {'Authorization': 'Bearer $token'},
    );
    _callChannelSub = _callChannel!.stream.listen(
      _handleCallWsMessage,
      onDone: _onCallWsDone,
      onError: (_) => _onCallWsDone(),
    );
    _pingTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      _callChannel?.sink.add(jsonEncode({'type': 'ping'}));
    });
    // Timeout por intento: si el canal TCP queda stalled (sin internet, el OS
    // no reporta error inmediatamente), forzar limpieza y agendar siguiente backoff.
    _connectAttemptTimer?.cancel();
    _connectAttemptTimer = Timer(
      const Duration(seconds: _connectAttemptTimeoutSeconds),
      _onConnectAttemptTimeout,
    );
  }

  void _onConnectAttemptTimeout() {
    _connectAttemptTimer = null;
    if (_callChannel == null || _isTerminalState(_state)) return;
    // Limpieza manual del canal stalled (no estamos dentro del callback del stream)
    final sub = _callChannelSub;
    final ch = _callChannel;
    _callChannelSub = null;
    _callChannel = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    sub?.cancel();
    try {
      ch?.sink.close();
    } catch (_) {}
    // Mismo patrón que _onCallWsDone: reintentar siempre que la llamada
    // siga viva, no solo tras una racha de desconexiones.
    if (_callInfo != null && !_isTerminalState(_state)) {
      if (!_hasConnectionIssue) {
        _hasConnectionIssue = true;
        notifyListeners();
        _startConnectionIssueTimer();
      }
      _scheduleWsReconnect();
    }
  }

  void _disconnectCallWs() {
    _connectAttemptTimer?.cancel();
    _connectAttemptTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _wsReconnectAttempts = 0;
    _connectionIssueTimer?.cancel();
    _connectionIssueTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _callChannelSub?.cancel();
    _callChannelSub = null;
    _callChannel?.sink.close();
    _callChannel = null;
  }

  void _onCallWsDone() {
    // Guard: onError + onDone pueden dispararse ambos por el mismo cierre.
    // Si ya procesamos el cierre (ambos son null), salir.
    if (_callChannelSub == null && _callChannel == null) return;

    final closeCode = _callChannel?.closeCode;
    _pingTimer?.cancel();
    _pingTimer = null;
    // No llamar cancel()/sink.close() aquí -- estamos DENTRO del callback
    // del stream y eso rompería el guard de doble disparo. Solo nullear.
    _callChannelSub = null;
    _callChannel = null;

    if (_isTerminalState(_state)) return; // call_ended ya procesó el estado

    // 4004 = JWT con protocol_version desactualizado -- se intenta UNA
    // renovación de sesión antes de dar la llamada por perdida.
    if (closeCode == 4004 &&
        !_triedTokenRefreshOnProtocolMismatch &&
        _callInfo != null) {
      _triedTokenRefreshOnProtocolMismatch = true;
      final callId = _callInfo!.callId;
      Future.microtask(() async {
        if (_isTerminalState(_state) || _callInfo?.callId != callId) return;
        debugPrint(
          '[CallService] WS cerrado por protocol_version_mismatch (4004), '
          'renovando sesión antes de reintentar...',
        );
        final refreshed = await SessionService().performRefresh();
        if (_isTerminalState(_state) || _callInfo?.callId != callId) return;
        if (refreshed) {
          _connectCallWs(callId);
        } else {
          debugPrint(
            '[CallService] No se pudo renovar la sesión tras 4004; '
            'terminando la llamada.',
          );
          await _leaveAgoraChannel();
          _setState(CallState.ended);
          _scheduleReset();
        }
      });
      return;
    }

    // Códigos fatales: el servidor rechazó la conexión, no tiene sentido reintentar
    if (closeCode != null && _isFatalCloseCode(closeCode)) {
      Future.microtask(() async {
        if (_isTerminalState(_state)) return;
        await _leaveAgoraChannel();
        _setState(CallState.ended);
        _scheduleReset();
      });
      return;
    }

    // WS caído por red: mostrar indicador y agendar reconexión + gracia local
    if (_callInfo != null) {
      if (!_hasConnectionIssue) {
        // Solo en la primera detección: activar banner e iniciar el timer de 15s.
        // Los fallos de reconexión posteriores NO deben resetear el timer.
        _hasConnectionIssue = true;
        notifyListeners();
        _startConnectionIssueTimer();
      }
      _scheduleWsReconnect();
    }
  }

  void _startConnectionIssueTimer() {
    _connectionIssueTimer?.cancel();
    _connectionIssueTimer = Timer(
      const Duration(seconds: _connectionIssueTimeoutSeconds),
      () {
        _connectionIssueTimer = null;
        if (_hasConnectionIssue && !_isTerminalState(_state)) {
          Future.microtask(() async {
            if (_isTerminalState(_state)) return;
            await _leaveAgoraChannel();
            _setState(CallState.ended);
            _scheduleReset();
          });
        }
      },
    );
  }

  bool _isFatalCloseCode(int code) =>
      const {4010, 4029, 4003, 4004, 4040}.contains(code);

  void _scheduleWsReconnect() {
    _reconnectTimer?.cancel();
    if (_wsReconnectAttempts >= _wsReconnectDelays.length) {
      // Máx intentos agotados — terminar llamada localmente
      Future.microtask(() async {
        await _leaveAgoraChannel();
        _setState(CallState.ended);
        _scheduleReset();
      });
      return;
    }
    final delay = _wsReconnectDelays[_wsReconnectAttempts];
    _wsReconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delay), () {
      final id = _callInfo?.callId;
      if (id != null && id.isNotEmpty && !_isTerminalState(_state)) {
        _connectCallWs(id);
      }
    });
  }

  void _handleCallWsMessage(dynamic raw) {
    final data = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (data['type'] as String?) {
      case 'session_state':
        _connectAttemptTimer?.cancel();
        _connectAttemptTimer = null;
        _wsReconnectAttempts = 0;
        _hasConnectionIssue = false;
        _peerHasConnectionIssue = false;
        _connectionIssueTimer?.cancel();
        _connectionIssueTimer = null;
        final estado = data['estado'] as String? ?? '';
        final elapsed = data['elapsed_seconds'] as int? ?? 0;
        if (estado == 'active' &&
            _callInfo != null &&
            _state != CallState.active) {
          _callStartTime = DateTime.now().subtract(Duration(seconds: elapsed));
          _setState(CallState.active);
        }
        // Solicitar resincronización del timer para confirmar el valor del servidor
        if (estado == 'active') {
          _callChannel?.sink.add(jsonEncode({'type': 'request_timer_sync'}));
        }

      case 'timer_sync':
        final elapsed = data['elapsed_seconds'] as int? ?? 0;
        _callStartTime = DateTime.now().subtract(Duration(seconds: elapsed));
        notifyListeners();

      case 'token_renewed':
        final newToken = data['token'] as String?;
        if (newToken != null) {
          _callInfo = _callInfo?.copyWith(token: newToken);
          _engine?.renewToken(newToken);
        }

      case 'call_ended':
        if (_isTerminalState(_state)) break;
        // Cancelar timers inmediatamente para que no disparen sobre WS ya cerrado
        _pingTimer?.cancel();
        _pingTimer = null;
        _connectionIssueTimer?.cancel();
        _connectionIssueTimer = null;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        final reason = data['reason'] as String? ?? 'unknown';
        final newState = switch (reason) {
          'timeout' => CallState.timeout,
          'rejected' => CallState.rejected,
          _ => CallState.ended,
        };
        // Estado terminal SÍNCRONO: _onCallWsDone lo verá y no reintentará reconexión.
        _setState(newState);
        Future.microtask(() async {
          await _leaveAgoraChannel();
          _scheduleReset();
        });

      case 'call_accepted':
        // Notificación por WS cuando el proveedor acepta (más rápido que FCM)
        if (_callInfo != null &&
            !_callInfo!.isIncoming &&
            (_state == CallState.calling || _state == CallState.ringing)) {
          handleCallAccepted({'call_id': _callInfo!.callId});
        }

      case 'peer_disconnected':
        _peerHasConnectionIssue = true;
        notifyListeners();

      case 'peer_connected':
        _peerHasConnectionIssue = false;
        notifyListeners();

      case 'pong':
        break;
    }
  }

  String _buildCallWsUrl(String callId) {
    var base = ApiConfig.apiBaseUrl;
    if (base.startsWith('https://')) {
      base = 'wss://${base.substring(8)}';
    } else if (base.startsWith('http://')) {
      base = 'ws://${base.substring(7)}';
    }
    return '$base/streaming/call/$callId/ws';
  }
}
