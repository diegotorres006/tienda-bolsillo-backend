import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:tienda_bolsillo/app_bootstrap.dart';
import 'package:tienda_bolsillo/firebase_options.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es', null);

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // El background handler debe registrarse ANTES de cualquier otra
  // inicialización de Firebase Messaging.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  // Construir la app y obtener referencias a los servicios
  final result = await buildApp();

  runApp(result.app);

  // Programar tareas post-frame (getInitialMessage, fetchNotifications, etc.)
  schedulePostFrameTasks(
    callService: result.callService,
    notificationService: result.notificationService,
    chatService: result.chatService,
  );
}
