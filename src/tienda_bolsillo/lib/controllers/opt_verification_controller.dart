import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/data/password_reset_service.dart';

class OtpVerificationController extends ChangeNotifier {
  /// Identificador del usuario (email o teléfono).
  final String identifier;

  final int otpLength;

  List<String> _otpDigits = [];

  bool _isLoading = false;

  bool _isResending = false;

  int _countdown = 60;

  bool _canResend = false;

  bool _isDisposed = false;

  // Se incrementa en cada startCountdown() para que un bucle anterior se
  // detenga en vez de seguir corriendo en paralelo.
  int _countdownGeneration = 0;

  OtpVerificationController({
    required this.identifier,
    this.otpLength = 6,
    PasswordResetService? service,
  }) : _service = service ?? PasswordResetService() {
    _otpDigits = List.filled(otpLength, '');
  }

  final PasswordResetService _service;

  List<String> get otpDigits => _otpDigits;

  bool get isLoading => _isLoading;

  bool get isResending => _isResending;

  int get countdown => _countdown;

  bool get canResend => _canResend;

  bool get isOtpComplete => _otpDigits.every((digit) => digit.isNotEmpty);

  bool get canSubmit => isOtpComplete && !_isLoading;

  String get otpCode => _otpDigits.join();

  /// Identificador enmascarado: emails muestran los primeros 2 caracteres,
  /// teléfonos los primeros 3 y últimos 3 dígitos.
  String get formattedIdentifier {
    if (identifier.contains('@')) {
      final parts = identifier.split('@');
      final username = parts[0];
      final domain = parts[1];
      if (username.length > 2) {
        return '${username.substring(0, 2)}***@$domain';
      }
      return identifier;
    } else {
      if (identifier.length > 6) {
        return '${identifier.substring(0, 3)}***${identifier.substring(identifier.length - 3)}';
      }
      return identifier;
    }
  }

  void updateOtpDigit(int index, String value) {
    if (index >= 0 && index < otpLength) {
      _otpDigits[index] = value;
      notifyListeners();
    }
  }

  /// Distribuye un texto pegado a partir de [index], uno por casilla.
  /// Retorna el índice del último dígito llenado, o -1 si quedó vacío.
  int pasteFrom(int index, String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (cleaned.isEmpty) return -1;
    int lastFilled = index - 1;
    for (int i = 0; i < cleaned.length && index + i < otpLength; i++) {
      _otpDigits[index + i] = cleaned[i];
      lastFilled = index + i;
    }
    notifyListeners();
    return lastFilled;
  }

  void clearOtp() {
    _otpDigits = List.filled(otpLength, '');
    notifyListeners();
  }

  /// El temporizador cuenta desde [_countdown] segundos hasta 0.
  /// Cuando llega a 0, habilita el botón de reenvío.
  void startCountdown() {
    _countdown = 60;
    _canResend = false;
    notifyListeners();

    final generation = ++_countdownGeneration;
    _runCountdown(generation);
  }

  Future<void> _runCountdown(int generation) async {
    while (_countdown > 0 && generation == _countdownGeneration) {
      await Future.delayed(const Duration(seconds: 1));
      if (_isDisposed || generation != _countdownGeneration) return;
      _countdown--;

      if (_countdown == 0) {
        _canResend = true;
      }

      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  /// Verifica el código OTP (mock): simula una llamada a API con delay de 1s.
  Future<bool> verifyOtp() async {
    if (!canSubmit) return false;

    _isLoading = true;
    notifyListeners();

    try {
      await _service.verifyResetCode(email: identifier.trim(), code: otpCode);
      return true;
    } catch (e) {
      debugPrint('Error verifying OTP: $e');
      // Propagar el error para que la UI lo muestre
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Reenvía el código OTP (mock): limpia el código actual y reinicia el
  /// temporizador.
  Future<bool> resendOtp({bool force = false}) async {
    if (!force && (!_canResend || _isResending)) return false;

    _isResending = true;
    notifyListeners();

    try {
      await _service.requestReset(email: identifier.trim());

      clearOtp();
      startCountdown();

      return true;
    } catch (e) {
      debugPrint('Error resending OTP: $e');
      return false;
    } finally {
      _isResending = false;
      notifyListeners();
    }
  }

  void reset() {
    _otpDigits = List.filled(otpLength, '');
    _isLoading = false;
    _isResending = false;
    _countdown = 60;
    _canResend = false;
    notifyListeners();
  }
}
