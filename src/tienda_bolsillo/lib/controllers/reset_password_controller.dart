import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/data/password_reset_service.dart';

class ResetPasswordController extends ChangeNotifier {
  final PasswordResetService _service;
  final String _code;

  String _password = '';
  String _confirmPassword = '';

  bool _obscurePassword = true;

  bool _obscureConfirmPassword = true;

  bool _isLoading = false;

  String? _errorMessage;

  ResetPasswordController({required String code, PasswordResetService? service})
    : _code = code,
      _service = service ?? PasswordResetService();

  String get password => _password;

  String get confirmPassword => _confirmPassword;

  String? get errorMessage => _errorMessage;

  bool get obscurePassword => _obscurePassword;

  bool get obscureConfirmPassword => _obscureConfirmPassword;

  bool get isLoading => _isLoading;

  bool get hasMinLength => _password.length >= 8;

  bool get hasUpperCase => _password.contains(RegExp(r'[A-Z]'));

  bool get hasLowerCase => _password.contains(RegExp(r'[a-z]'));

  bool get hasNumber => _password.contains(RegExp(r'[0-9]'));

  bool get hasSpecialChar =>
      _password.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'));

  bool get passwordsMatch =>
      _password.isNotEmpty &&
      _confirmPassword.isNotEmpty &&
      _password == _confirmPassword;

  bool get isPasswordValid =>
      hasMinLength &&
      hasUpperCase &&
      hasLowerCase &&
      hasNumber &&
      hasSpecialChar;

  bool get canSubmit => isPasswordValid && passwordsMatch && !_isLoading;

  void updatePassword(String value) {
    if (_password != value) {
      _password = value;
      notifyListeners();
    }
  }

  void updateConfirmPassword(String value) {
    if (_confirmPassword != value) {
      _confirmPassword = value;
      notifyListeners();
    }
  }

  void togglePasswordVisibility() {
    _obscurePassword = !_obscurePassword;
    notifyListeners();
  }

  void toggleConfirmPasswordVisibility() {
    _obscureConfirmPassword = !_obscureConfirmPassword;
    notifyListeners();
  }

  String? getPasswordError() {
    if (_password.isEmpty) {
      return 'Por favor, ingresa una contraseña';
    }
    if (!isPasswordValid && _password.isNotEmpty) {
      return 'La contraseña no cumple todos los requisitos';
    }
    return null;
  }

  String? getConfirmPasswordError() {
    if (_confirmPassword.isEmpty) {
      return 'Por favor, confirma tu contraseña';
    }
    if (_confirmPassword != _password) {
      return 'Las contraseñas no coinciden';
    }
    return null;
  }

  Future<bool> savePassword() async {
    if (!canSubmit) return false;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _service.resetPassword(code: _code, newPassword: _password);

      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      debugPrint('Error saving password: $e');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void reset() {
    _password = '';
    _confirmPassword = '';
    _obscurePassword = true;
    _obscureConfirmPassword = true;
    _isLoading = false;
    notifyListeners();
  }
}
