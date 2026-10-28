// Llamada uno a uno
library;

enum CallState {
  idle,
  calling, // cliente inició, esperando FCM al proveedor
  ringing, // proveedor recibió FCM, timbrando
  connecting, // proveedor aceptó, obteniendo tokens Agora
  active, // ambos en canal Agora
  rejected,
  timeout,
  ended,
}

class InitiateCallResponse {
  final String callId;
  const InitiateCallResponse({required this.callId});

  factory InitiateCallResponse.fromJson(Map<String, dynamic> json) =>
      InitiateCallResponse(callId: json['call_id'] as String);
}

class CallTokenResponse {
  final String channel;
  final String token;
  final String appId;
  final int uid;

  const CallTokenResponse({
    required this.channel,
    required this.token,
    required this.appId,
    required this.uid,
  });

  factory CallTokenResponse.fromJson(Map<String, dynamic> json) =>
      CallTokenResponse(
        channel: json['channel'] as String,
        token: json['token'] as String,
        appId: json['app_id'] as String,
        uid: json['uid'] as int,
      );
}

class IncomingCallPayload {
  final String callId;
  final String callerName;
  final int dispositivoId;
  final int? usuarioId;

  const IncomingCallPayload({
    required this.callId,
    required this.callerName,
    required this.dispositivoId,
    this.usuarioId,
  });

  factory IncomingCallPayload.fromFcm(Map<String, dynamic> data) =>
      IncomingCallPayload(
        callId: data['call_id'] as String,
        callerName: (data['caller_name'] as String? ?? '').trim().isEmpty
            ? 'Cliente'
            : data['caller_name'] as String,
        dispositivoId: int.parse(data['dispositivo_id'] as String),
        usuarioId: int.tryParse(data['usuario_id']?.toString() ?? ''),
      );
}

class ActiveCallInfo {
  final String callId;
  final String remoteName;
  final bool isIncoming; // true = proveedor (recibe), false = cliente (inicia)
  final int? dispositivoId; // solo para proveedor

  final String? channel;
  final String? token;
  final String? appId;
  final int? myUid;

  const ActiveCallInfo({
    required this.callId,
    required this.remoteName,
    required this.isIncoming,
    this.dispositivoId,
    this.channel,
    this.token,
    this.appId,
    this.myUid,
  });

  ActiveCallInfo copyWith({
    String? callId,
    String? channel,
    String? token,
    String? appId,
    int? myUid,
  }) => ActiveCallInfo(
    callId: callId ?? this.callId,
    remoteName: remoteName,
    isIncoming: isIncoming,
    dispositivoId: dispositivoId,
    channel: channel ?? this.channel,
    token: token ?? this.token,
    appId: appId ?? this.appId,
    myUid: myUid ?? this.myUid,
  );

  bool get hasAgoraCredentials =>
      channel != null && token != null && appId != null && myUid != null;
}
