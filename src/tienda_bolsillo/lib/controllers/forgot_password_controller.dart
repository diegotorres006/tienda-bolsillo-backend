import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/data/password_reset_service.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class ForgotPasswordController extends ChangeNotifier {
  ForgotPasswordController({PasswordResetService? service})
    : _service = service ?? PasswordResetService();

  final PasswordResetService _service;

  /// Email de registro del usuario.
  String _identifier = '';

  bool _isLoading = false;

  String get identifier => _identifier;

  bool get isLoading => _isLoading;

  String? _errorMessage;

  String? get errorMessage => _errorMessage;

  bool get isIdentifierValid {
    if (_identifier.trim().isEmpty) return false;
    return _isValidEmail(_identifier.trim());
  }

  bool get canSubmit => isIdentifierValid && !_isLoading;

  void updateIdentifier(String value) {
    if (_identifier != value) {
      _identifier = value;
      notifyListeners();
    }
  }

  bool _isValidEmail(String email) {
    final emailRegex = RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    );
    return emailRegex.hasMatch(email);
  }

  String? getIdentifierError() {
    if (_identifier.trim().isEmpty) {
      return 'Por favor, ingresa tu email';
    }

    if (!_isValidEmail(_identifier.trim())) {
      return 'Por favor, ingresa un email válido';
    }

    return null;
  }

  Future<bool> sendRecoveryCode() async {
    if (!canSubmit) return false;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final exists = await _service.isEmailRegistered(_identifier.trim());
      if (!exists) {
        _errorMessage =
            'El correo que ingresaste no está registrado. Prueba con otro.';
        return false;
      }

      await _service.requestReset(email: _identifier.trim());

      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      debugPrint('Error sending recovery code: $e');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void reset() {
    _identifier = '';
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }
}
