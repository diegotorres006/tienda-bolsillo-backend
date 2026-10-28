/// CacheService — caché local persistente con Hive.
///
/// Uso simple con JSON strings — sin type adapters ni code generation.
/// Cada caja (box) es un namespace; se usa la caja "app_cache" por defecto.
///
/// Ejemplo:
///   await CacheService.put('chat_conversaciones', jsonEncode(list));
///   final raw = CacheService.get('chat_conversaciones');
library;

import 'package:hive_flutter/hive_flutter.dart';

class CacheService {
  static const _boxName = 'app_cache';
  static Box? _box;

  /// Inicializar Hive. Llamar una vez en main / app_bootstrap.
  /// Si falla (p.ej. en web sin soporte de path_provider) el servicio
  /// funciona de forma degradada: todas las operaciones son no-ops.
  static Future<void> init() async {
    try {
      await Hive.initFlutter();
      _box = await Hive.openBox(_boxName);
    } catch (_) {
      _box = null;
    }
  }

  static Box? get _b => _box;

  // ── Operaciones básicas ────────────────────────────────────────────────────

  static Future<void> put(String key, String value) async {
    try {
      await _b?.put(key, value);
    } catch (_) {}
  }

  static String? get(String key) {
    try {
      return _b?.get(key) as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<void> delete(String key) async {
    try {
      await _b?.delete(key);
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _b?.clear();
    } catch (_) {}
  }

  // ── Helpers de expiración ─────────────────────────────────────────────────

  static Future<void> putWithTtl(
    String key,
    String value, {
    Duration ttl = const Duration(minutes: 15),
  }) async {
    try {
      final expiry = DateTime.now().add(ttl).millisecondsSinceEpoch;
      await _b?.put('${key}__exp', expiry.toString());
      await _b?.put(key, value);
    } catch (_) {}
  }

  static String? getIfFresh(String key) {
    try {
      final expRaw = _b?.get('${key}__exp') as String?;
      if (expRaw == null) return null;
      final exp = int.tryParse(expRaw) ?? 0;
      if (DateTime.now().millisecondsSinceEpoch > exp) return null;
      return _b?.get(key) as String?;
    } catch (_) {
      return null;
    }
  }
}
