import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/opt_verification_controller.dart';
import 'package:tienda_bolsillo/screens/reset_password_screen.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/login_logo.dart';
import 'package:tienda_bolsillo/widgets/otp_digit_box.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class OtpVerificationScreen extends StatefulWidget {
  final String identifier;
  final int otpLength;

  const OtpVerificationScreen({
    super.key,
    required this.identifier,
    this.otpLength = 6,
  });

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  late final OtpVerificationController _controller;
  late List<TextEditingController> _textControllers;
  late List<FocusNode> _focusNodes;

  @override
  void initState() {
    super.initState();
    _controller = OtpVerificationController(
      identifier: widget.identifier,
      otpLength: widget.otpLength,
    );
    _controller.addListener(_onControllerUpdate);
    _controller.startCountdown();

    _initializeControllers();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();

    for (var controller in _textControllers) {
      controller.dispose();
    }
    for (var focusNode in _focusNodes) {
      focusNode.dispose();
    }

    super.dispose();
  }

  void _initializeControllers() {
    _textControllers = List.generate(
      widget.otpLength,
      (index) => TextEditingController(),
    );
    _focusNodes = List.generate(widget.otpLength, (index) => FocusNode());
  }

  void _onControllerUpdate() {
    setState(() {});
  }

  void _onChanged(int index, String value) {
    if (value.length > 1) {
      // Pegado: distribuye cada carácter a partir del campo actual.
      final lastFilled = _controller.pasteFrom(index, value);
      if (lastFilled < 0) return;
      for (int i = index; i <= lastFilled; i++) {
        _textControllers[i].value = TextEditingValue(
          text: _controller.otpDigits[i],
          selection: const TextSelection.collapsed(offset: 1),
        );
      }
      final nextFocus = lastFilled < widget.otpLength - 1
          ? lastFilled + 1
          : lastFilled;
      _focusNodes[nextFocus].requestFocus();
      return;
    }

    _controller.updateOtpDigit(index, value);

    if (value.isNotEmpty && index < widget.otpLength - 1) {
      _focusNodes[index + 1].requestFocus();
    }

    if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _onChanged(0, text);
  }

  Future<bool> _handleResend({bool force = false}) async {
    final success = await _controller.resendOtp(force: force);

    if (mounted && success) {
      for (var controller in _textControllers) {
        controller.clear();
      }
      _focusNodes[0].requestFocus();

      AppDialog.success(
        context,
        title: 'Código enviado',
        message:
            'Hemos enviado un nuevo código a ${widget.identifier}. Revisa tu bandeja de entrada.',
      );
    }

    return success;
  }

  Future<void> _handleVerify() async {
    try {
      final success = await _controller.verifyOtp();

      if (mounted && success) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                ResetPasswordScreen(code: _controller.otpCode),
          ),
        );
      }
    } catch (e) {
      // Log para desarrolladores (no mostrarlo al usuario)
      debugPrint('OTP verification failed: $e');

      const userMessage =
          'El código ingresado no coincide. Revisa tu correo (incluida la carpeta de spam) y vuelve a intentarlo.'
          '\n\nSi no recibiste el código, pulsa "Reenviar código".';

      if (!mounted) return;
      await AppDialog.warn(
        context,
        title: 'Código incorrecto',
        message: userMessage,
        confirmLabel: 'Reenviar código',
        cancelLabel: 'Reintentar',
      ).then((confirmed) async {
        if (confirmed) {
          final success = await _handleResend(force: true);
          if (success && mounted) {
            for (var controller in _textControllers) {
              controller.clear();
            }
            _focusNodes[0].requestFocus();
          }
        }
      });

      // Mantener campos editables y colocar foco en el primer dígito vacío
      if (!mounted) return;
      int focusIndex = 0;
      for (var i = 0; i < _controller.otpDigits.length; i++) {
        if (_controller.otpDigits[i].isEmpty) {
          focusIndex = i;
          break;
        }
        focusIndex = i; // si todos están llenos, colocar al último
      }
      _focusNodes[focusIndex].requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: AppBar(
        backgroundColor: AppTheme.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            LucideIcons.chevronLeft,
            color: AppTheme.textPrimary,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

              const LoginLogo(),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

              Text(
                'Verificación de código',
                style: AppTheme.titleLarge,
                textAlign: TextAlign.center,
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

              Text(
                'Hemos enviado un código de ${widget.otpLength} dígitos a',
                style: AppTheme.bodyMedium.copyWith(
                  color: AppTheme.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

              Text(
                _controller.formattedIdentifier,
                style: AppTheme.bodyMedium.copyWith(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  widget.otpLength,
                  (index) => Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppTheme.scale(context, AppTheme.spacing3),
                    ),
                    child: OtpDigitBox(
                      controller: _textControllers[index],
                      focusNode: _focusNodes[index],
                      onChanged: (value) => _onChanged(index, value),
                    ),
                  ),
                ),
              ),

              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: _controller.isLoading ? null : _pasteFromClipboard,
                  icon: const Icon(
                    LucideIcons.clipboardPaste,
                    size: AppTheme.icon16,
                  ),
                  label: const Text('Pegar código'),
                ),
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),

              CustomButton(
                text: 'Validar código',
                onPressed: _controller.canSubmit ? _handleVerify : null,
                isLoading: _controller.isLoading,
                trailingIcon: !_controller.isLoading
                    ? const Icon(
                        LucideIcons.checkCircle,
                        color: AppTheme.white,
                        size: AppTheme.icon20,
                      )
                    : null,
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),

              if (!_controller.canResend)
                Text(
                  'Reenviar código en ${_controller.countdown} segundos',
                  style: AppTheme.caption.copyWith(
                    color: AppTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                )
              else
                Center(
                  child: TextButton(
                    onPressed: !_controller.isResending ? _handleResend : null,
                    child: _controller.isResending
                        ? SizedBox(
                            width: AppTheme.scale(context, 20),
                            height: AppTheme.scale(context, 20),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppTheme.primaryColor,
                              ),
                            ),
                          )
                        : Text(
                            'Reenviar código',
                            style: AppTheme.linkLabel.copyWith(
                              color: AppTheme.primaryColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
