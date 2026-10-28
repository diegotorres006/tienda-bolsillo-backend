import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tienda_bolsillo/core/session/saved_account.dart';

/// Persiste la lista de cuentas guardadas para el selector de cuentas
/// (login rápido). Usa almacenamiento cifrado (Keychain/Keystore) porque,
/// a diferencia del token de la sesión activa, aquí se acumulan refresh
/// tokens de varias cuentas en el mismo dispositivo.
class SavedAccountsService {
  static const _storageKey = 'saved_accounts_v1';

  final FlutterSecureStorage _storage;

  SavedAccountsService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  Future<List<SavedAccount>> getAll() async {
    final raw = await _storage.read(key: _storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => SavedAccount.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> remember(SavedAccount account) async {
    final accounts = await getAll();
    accounts.removeWhere((a) => a.userId == account.userId);
    accounts.add(account);
    await _persist(accounts);
  }

  Future<void> remove(int userId) async {
    final accounts = await getAll();
    accounts.removeWhere((a) => a.userId == userId);
    await _persist(accounts);
  }

  Future<void> _persist(List<SavedAccount> accounts) async {
    await _storage.write(
      key: _storageKey,
      value: jsonEncode(accounts.map((a) => a.toJson()).toList()),
    );
  }
}
