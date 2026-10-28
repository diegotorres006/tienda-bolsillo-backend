import 'package:tienda_bolsillo/service/auth_service.dart';

/// Cuenta guardada localmente para el selector de cuentas (login rápido sin
/// reescribir credenciales). Nunca contiene la contraseña — solo el refresh
/// token, que es lo único que hace falta para reactivar la sesión (ver
/// `SavedAccountsService`).
class SavedAccount {
  final int userId;
  final String email;
  final UserRole role;
  final String refreshToken;

  const SavedAccount({
    required this.userId,
    required this.email,
    required this.role,
    required this.refreshToken,
  });

  factory SavedAccount.fromJson(Map<String, dynamic> json) => SavedAccount(
    userId: json['user_id'] as int,
    email: json['email'] as String,
    role: UserRole.fromString(json['role'] as String),
    refreshToken: json['refresh_token'] as String,
  );

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'email': email,
    'role': role.value,
    'refresh_token': refreshToken,
  };
}
