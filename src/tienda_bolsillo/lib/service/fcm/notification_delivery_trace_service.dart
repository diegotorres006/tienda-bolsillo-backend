import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

import 'package:tienda_bolsillo/config/api_config.dart';

/// Instrumentación TEMPORAL de diagnóstico (ver investigación de delay de
/// notificaciones push, sección "8. Diagnóstico basado en timestamps").
///
/// Reporta al backend cuándo Flutter recibió un push y cuándo se llamó
/// `show()` del plugin local, correlacionado por `fcm_message_id` con la
/// fila que el backend ya escribió al enviarlo (ver
/// `NotificationService.send_to_users` / `notification_delivery_trace_service.py`).
///
/// Se llama tanto desde el isolate de background como desde el foreground
/// -- por eso usa `http.Client` directo (no `AuthenticatedHttpClient`): el
/// isolate de background no tiene la sesión cargada en memoria
/// (`SessionService` es un singleton in-memory por isolate), y el endpoint
/// no requiere autenticación a propósito. Nunca debe afectar la entrega
/// real del banner: cualquier falla se traga en silencio con timeout corto.
class NotificationDeliveryTraceService {
  NotificationDeliveryTraceService._();

  static final http.Client _client = http.Client();

  static Future<void> report({
    required String? fcmMessageId,
    required DateTime receivedByFlutterAt,
    DateTime? localNotificationShowCalledAt,
    required String appState,
  }) async {
    // Sin id no hay con qué correlacionar la fila que ya escribió el backend.
    if (fcmMessageId == null || fcmMessageId.isEmpty) return;
    try {
      bool? batteryExempt;
      if (Platform.isAndroid) {
        batteryExempt = await Permission.ignoreBatteryOptimizations.isGranted;
      }
      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/fcm/delivery-trace');
      await _client
          .patch(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'fcm_message_id': fcmMessageId,
              'received_by_flutter_at': receivedByFlutterAt
                  .toUtc()
                  .toIso8601String(),
              if (localNotificationShowCalledAt != null)
                'local_notification_show_called_at': localNotificationShowCalledAt
                    .toUtc()
                    .toIso8601String(),
              'app_state': appState,
              if (batteryExempt != null)
                'battery_optimization_exempt': batteryExempt,
              'client_os_version': Platform.operatingSystemVersion,
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Diagnóstico best-effort: nunca debe interferir con mostrar el banner.
    }
  }
}
