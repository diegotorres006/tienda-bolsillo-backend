import 'package:permission_handler/permission_handler.dart';

/// Servicio centralizado de permisos para llamadas.
/// Valida micrófono y cámara antes de unirse a un canal Agora.
class PermissionService {
  /// Solicita micrófono (y cámara si es videollamada).
  /// Retorna true si todos los permisos fueron concedidos.
  static Future<bool> requestCallPermissions({bool video = true}) async {
    final List<Permission> required = [Permission.microphone];
    if (video) required.add(Permission.camera);

    final Map<Permission, PermissionStatus> results = await required.request();

    final allGranted = results.values.every(
      (s) => s == PermissionStatus.granted,
    );

    return allGranted;
  }

  static Future<bool> hasMicrophonePermission() =>
      Permission.microphone.isGranted;

  static Future<bool> hasCameraPermission() => Permission.camera.isGranted;

  /// Abre la configuración del sistema si el usuario denegó permanentemente.
  static Future<void> openSettings() => openAppSettings();
}
