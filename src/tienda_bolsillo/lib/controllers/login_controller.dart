import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/service/fcm/i_device_id_provider.dart';
import 'package:tienda_bolsillo/service/fcm/secure_storage_device_id_provider.dart';

class LoginController extends ChangeNotifier {
  final AuthService _authService;
  final IDeviceIdProvider _deviceIdProvider;

  LoginState _state = LoginState.initial;

  String? _errorMessage;

  /// Identificador del usuario (email o teléfono).
  String _identifier = '';

  String _password = '';

  bool _isPasswordVisible = false;

  AuthResponse? _authResponse;

  bool _requiresUpdate = false;

  LoginController({
    required AuthService authService,
    IDeviceIdProvider? deviceIdProvider,
  }) : _authService = authService,
       _deviceIdProvider = deviceIdProvider ?? SecureStorageDeviceIdProvider();

  LoginState get state => _state;

  String? get errorMessage => _errorMessage;

  String get identifier => _identifier;

  String get password => _password;

  bool get isPasswordVisible => _isPasswordVisible;

  AuthResponse? get authResponse => _authResponse;

  bool get requiresUpdate => _requiresUpdate;

  bool get canSubmit =>
      _identifier.trim().isNotEmpty && _password.trim().isNotEmpty;

  void updateIdentifier(String value) {
    if (_identifier != value) {
      _identifier = value;
      _clearError();
      notifyListeners();
    }
  }

  void updatePassword(String value) {
    if (_password != value) {
      _password = value;
      _clearError();
      notifyListeners();
    }
  }

  void togglePasswordVisibility() {
    _isPasswordVisible = !_isPasswordVisible;
    notifyListeners();
  }

  void _clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  bool _validateForm() {
    if (_identifier.trim().isEmpty) {
      _setError('Por favor, ingresa tu email o número de teléfono');
      return false;
    }

    if (_password.trim().isEmpty) {
      _setError('Por favor, ingresa tu contraseña');
      return false;
    }

    final identifier = _identifier.trim();
    final isEmail = identifier.contains('@') && identifier.contains('.');
    final digitsOnly = identifier.replaceAll(RegExp(r'[^0-9]'), '');
    final isPhone =
        RegExp(r'^[0-9+\-\s()]+$').hasMatch(identifier) &&
        digitsOnly.length >= 7;

    if (!isEmail && !isPhone) {
      _setError('Por favor, ingresa un email o número de teléfono válido');
      return false;
    }

    return true;
  }

  void _setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  /// Procesa el inicio de sesión llamando a la API real.
  ///
  /// Valida el formulario y, si es válido, intenta autenticar al usuario
  /// mediante el servicio de autenticación inyectado.
  ///
  /// También persiste el token de acceso en SharedPreferences, bajo las
  /// mismas claves que usa `SessionService` (que las vuelve a escribir por
  /// su cuenta al completar el login) -- no es el único punto de
  /// persistencia de tokens de la app.
  ///
  /// Retorna `true` si el login fue exitoso, `false` en caso contrario.
  Future<bool> login() async {
    if (!_validateForm()) {
      return false;
    }

    _state = LoginState.loading;
    _requiresUpdate = false;
    _clearError();
    notifyListeners();

    try {
      final deviceId = await _deviceIdProvider.getDeviceId();
      final loginRequest = LoginRequest(
        email: _identifier.trim(),
        password: _password,
        deviceId: deviceId,
      );

      _authResponse = await _authService.login(loginRequest);

      if (_authResponse != null) {
        await _saveTokens(_authResponse!);
      }

      _state = LoginState.success;
      notifyListeners();
      return true;
    } on AuthException catch (e) {
      _state = LoginState.error;
      _requiresUpdate = e.statusCode == 426;
      _setError(e.message);
      return false;
    } catch (e) {
      _state = LoginState.error;
      _setError('Error inesperado. Por favor, intenta nuevamente.');
      return false;
    }
  }

  Future<void> _saveTokens(AuthResponse auth) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', auth.accessToken);
      if (auth.refreshToken != null) {
        await prefs.setString('refresh_token', auth.refreshToken!);
      }
    } catch (e) {
      debugPrint('Error guardando tokens: $e');
    }
  }

  void reset() {
    _state = LoginState.initial;
    _errorMessage = null;
    _identifier = '';
    _password = '';
    _isPasswordVisible = false;
    _authResponse = null;
    notifyListeners();
  }
}

enum LoginState { initial, loading, success, error }
