import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';

/// Excepción de optimización de batería (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`).
///
/// Android puede matar el isolate de background de FCM o retrasar/coalescer
/// las notificaciones locales cuando el fabricante aplica su propia gestión
/// de energía (Doze, "ahorro de batería" de Xiaomi/Samsung/etc.) -- eso pasa
/// incluso con el push llegando bien al dispositivo (confirmado por
/// `FLTFireMsgReceiver`), y explica por qué un emulador (sin esa gestión)
/// muestra los banners correctamente y un teléfono real no. Necesario para
/// que las notificaciones de pedidos/ofertas/pagos y las llamadas entrantes
/// lleguen a tiempo con la app en background.
class BatteryOptimizationService {
  BatteryOptimizationService._();

  static const _lastPromptedKey = 'battery_optimization_last_prompted_v2';

  /// Vuelve a preguntar como mucho una vez cada 7 días si la excepción
  /// sigue sin estar concedida -- ni tan seguido que moleste, ni "una sola
  /// vez para siempre" (versión anterior): varios fabricantes (Xiaomi,
  /// Samsung, Huawei) revocan la excepción por su cuenta más adelante,
  /// sobre todo a apps que pasan mucho tiempo en background como la de
  /// proveedor -- sin volver a preguntar, esa revocación quedaba sin
  /// ninguna forma de que el usuario se enterara ni de corregirla.
  static const _repromptInterval = Duration(days: 7);

  static Future<bool> isExempt() async {
    return Permission.ignoreBatteryOptimizations.isGranted;
  }

  /// Pide la excepción si todavía no está concedida, con un diálogo de
  /// contexto ANTES del diálogo nativo de Android: pedirlo en frío, sin
  /// explicar para qué, dispara un rechazo reflejo.
  ///
  /// Pensado para llamarse cada vez que el usuario entra a su pantalla
  /// principal (provider layout / cliente shell) -- no bloquea nada si
  /// decide posponerlo, y solo vuelve a insistir automáticamente después
  /// de [_repromptInterval] si para entonces sigue sin estar concedida.
  static Future<void> requestExemptionIfNeeded(BuildContext context) async {
    if (await isExempt()) return;

    final prefs = await SharedPreferences.getInstance();
    final lastPromptedMs = prefs.getInt(_lastPromptedKey);
    final now = DateTime.now();
    if (lastPromptedMs != null) {
      final last = DateTime.fromMillisecondsSinceEpoch(lastPromptedMs);
      if (now.difference(last) < _repromptInterval) return;
    }
    await prefs.setInt(_lastPromptedKey, now.millisecondsSinceEpoch);

    if (!context.mounted) return;
    final continuar = await AppDialog.confirm(
      context,
      title: 'Notificaciones y llamadas confiables',
      message:
          'Para que las notificaciones de tus pedidos, ofertas y pagos -- y '
          'las llamadas entrantes -- lleguen a tiempo incluso con la app '
          'cerrada, Tienda Bolsillo necesita que la excluyas del ahorro de '
          'batería de tu teléfono.',
      confirmLabel: 'Continuar',
      cancelLabel: 'Ahora no',
      confirmColor: AppTheme.primaryColor,
    );
    if (!continuar) return;

    await Permission.ignoreBatteryOptimizations.request();
  }

  /// Para el botón manual en el perfil: siempre abre el pedido nativo,
  /// sin depender de si ya se preguntó (o se rechazó) antes.
  static Future<bool> requestExemptionManually() async {
    if (await isExempt()) return true;
    final status = await Permission.ignoreBatteryOptimizations.request();
    return status.isGranted;
  }

  static Future<void> openSettings() => openAppSettings();
}
