import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Número en el ícono de la app (launcher badge). Sin estado en memoria a
/// propósito: el handler de FCM en background corre en un isolate aparte
/// que no comparte memoria con la app -- todo pasa por `SharedPreferences`,
/// que sí es seguro de usar desde cualquier isolate.
class AppBadgeService {
  static const _kCountKey = 'app_badge_count';

  static Future<void> setCount(int count) async {
    final safeCount = count < 0 ? 0 : count;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kCountKey, safeCount);
    try {
      await AppBadgePlus.updateBadge(safeCount);
    } catch (_) {
      // Launcher sin soporte de badge (o sin el permiso del fabricante) --
      // no hay nada más que hacer, no debe tumbar el flujo de notificación.
    }
  }

  /// Llamado desde el handler de background al mostrar una notificación:
  /// suma 1 al último conteo persistido. Es una aproximación optimista --
  /// `NotificationService.fetchUnreadCount()` la corrige con el valor real
  /// del backend en cuanto la app vuelve a foreground.
  static Future<void> increment() async {
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getInt(_kCountKey) ?? 0;
    await setCount(current + 1);
  }

  static Future<void> clear() => setCount(0);
}
