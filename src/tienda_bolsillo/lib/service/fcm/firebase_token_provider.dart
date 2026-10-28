import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'i_fcm_token_provider.dart';

/// Implementación de [IFcmTokenProvider] sobre Firebase Cloud Messaging.
///
/// Responsabilidad única: solicitar permisos del SO y obtener el token FCM.
/// No sabe nada del backend ni de la persistencia.
class FirebaseTokenProvider implements IFcmTokenProvider {
  final FirebaseMessaging _messaging;

  FirebaseTokenProvider({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  @override
  Future<String?> getToken() async {
    await _requestPermissions();
    return _messaging.getToken();
  }

  Future<void> _requestPermissions() async {
    if (kIsWeb) {
      final settings = await _messaging.requestPermission();
      if (settings.authorizationStatus != AuthorizationStatus.authorized) {
        throw Exception('Permiso de notificaciones denegado (Web)');
      }
      return;
    }

    if (Platform.isIOS) {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized) {
        throw Exception('Permiso de notificaciones denegado (iOS)');
      }
      return;
    }

    if (Platform.isAndroid) {
      final settings = await _messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        throw Exception('Permiso de notificaciones denegado (Android)');
      }
    }
  }
}
