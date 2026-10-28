import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/core/session/saved_accounts_service.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/screens/login_screen.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';

Future<void> showLogoutDialog(BuildContext context) async {
  final confirmed = await AppDialog.confirm(
    context,
    title: 'Cerrar sesión',
    message: '¿Estás seguro de que deseas cerrar sesión?',
    confirmLabel: 'Cerrar sesión',
  );

  if (confirmed != true) return;
  if (!context.mounted) return;

  // Igual que en switchAccount: colgar antes de cerrar sesión, o el
  // RtcEngine y el WS de señalización quedan vivos tras el logout.
  final callService = context.read<CallService>();
  if (callService.hasActiveCall) {
    await callService.endCall();
  }

  // Capturar antes de logout(): internamente termina en clearSession(),
  // que deja el userId en null.
  final userId = SessionService().userId;

  try {
    await AuthServiceFactory.create().logout();
  } catch (e) {
    debugPrint('Error durante logout: $e');
  }

  // El refresh token de esta cuenta ya quedó revocado en el backend — no
  // tiene sentido dejarla en el selector de cuentas guardadas.
  if (userId != null) {
    await SavedAccountsService().remove(userId);
  }

  if (navigatorKey.currentState != null) {
    navigatorKey.currentState!.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }
}

/// Cambia de cuenta sin cerrar sesión de verdad: solo limpia el estado local
/// activo (`SessionService.clearSession`, que NO revoca nada en el backend),
/// y lleva al selector de cuentas guardadas en [LoginScreen]. A diferencia de
/// [showLogoutDialog], la cuenta de la que se sale sigue disponible para
/// reactivarse con un toque — mismo patrón que Instagram/Gmail: cambiar de
/// cuenta ≠ cerrar sesión.
Future<void> switchAccount(BuildContext context) async {
  // CallService es un singleton que vive toda la vida del proceso — si hay
  // una llamada en curso (cualquier estado no terminal) para la cuenta que
  // se abandona, hay que colgarla antes de limpiar la sesión. De lo
  // contrario el RtcEngine sigue transmitiendo mic/cámara y el WS de
  // señalización queda abierto con el token de la cuenta anterior.
  final callService = context.read<CallService>();
  if (callService.hasActiveCall) {
    await callService.endCall();
  }

  // Antes de limpiar la sesión: desactivar esta cuenta en este dispositivo
  // (mientras el cliente HTTP todavía autentica como ella) para que deje
  // de recibir push aquí hasta que se vuelva a loguear. No desregistra el
  // token ni afecta a otras cuentas guardadas en el mismo dispositivo.
  final outgoingUserId = SessionService().userId;
  if (outgoingUserId != null) {
    await FcmRegistrationService.defaultInstance().deactivateOnThisDevice(
      outgoingUserId,
    );
  }

  await SessionService().clearSession();

  if (navigatorKey.currentState != null) {
    navigatorKey.currentState!.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }
}
