import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/service/email_verification_link_signal.dart';
import 'package:tienda_bolsillo/widgets/otp_digit_box.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Gestiona su propio timer de cuenta regresiva para no contaminar el estado
/// de la pantalla que lo invoca con lógica de UI del diálogo.
class OtpDialog extends StatefulWidget {
  final String title;
  final String destination;
  final int initialSecondsRemaining;
  final Future<void> Function(String code) onVerify;
  final Future<int?> Function() onResend;
  final VoidCallback onCancel;
  final VoidCallback onSuccess;
  // Opcional: si se abre desde el mismo dispositivo, el link del correo de
  // verificación autocompleta el código acá -- ver DeepLinkService.
  final EmailVerificationLinkSignal? deepLinkSignal;

  const OtpDialog({
    super.key,
    this.title = 'Verifica tu correo',
    required this.destination,
    required this.initialSecondsRemaining,
    required this.onVerify,
    required this.onResend,
    required this.onCancel,
    required this.onSuccess,
    this.deepLinkSignal,
  });

  @override
  State<OtpDialog> createState() => _OtpDialogState();
}

class _OtpDialogState extends State<OtpDialog> {
  static const _digitCount = 6;

  late final List<TextEditingController> _digitCtrls;
  late final List<FocusNode> _focusNodes;

  bool _verifying = false;
  bool _resending = false;
  String? _error;
  late int _secondsRemaining;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _digitCtrls = List.generate(_digitCount, (_) => TextEditingController());
    _focusNodes = List.generate(_digitCount, (_) => FocusNode());
    _secondsRemaining = widget.initialSecondsRemaining;
    _startTimer();
    widget.deepLinkSignal?.addListener(_onDeepLinkCode);

    if (widget.deepLinkSignal?.pendingCode != null) _onDeepLinkCode();
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.deepLinkSignal?.removeListener(_onDeepLinkCode);
    for (final c in _digitCtrls) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _onDeepLinkCode() {
    final code = widget.deepLinkSignal?.pendingCode;
    if (code == null) return;
    widget.deepLinkSignal?.consume();

    _onDigitChanged(0, code);
  }

  String get _code => _digitCtrls.map((c) => c.text).join();
  bool get _codeComplete => _code.length == _digitCount;

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        if (_secondsRemaining > 0) {
          _secondsRemaining--;
        } else {
          t.cancel();
        }
      });
    });
  }

  String get _countdownText {
    if (_secondsRemaining <= 0) return 'Código expirado';
    final m = _secondsRemaining ~/ 60;
    final s = _secondsRemaining % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  bool get _isExpired => _secondsRemaining <= 0;

  void _onDigitChanged(int index, String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');

    if (cleaned.isEmpty) {
      setState(() {});
      return;
    }

    if (cleaned.length > 1) {
      for (int i = 0; i < cleaned.length && index + i < _digitCount; i++) {
        _digitCtrls[index + i].value = TextEditingValue(
          text: cleaned[i],
          selection: const TextSelection.collapsed(offset: 1),
        );
      }
      final lastFilled = (index + cleaned.length - 1).clamp(0, _digitCount - 1);
      final nextFocus = lastFilled < _digitCount - 1
          ? lastFilled + 1
          : lastFilled;
      _focusNodes[nextFocus].requestFocus();
    } else {
      // Un solo carácter: normaliza el campo y avanza el foco
      _digitCtrls[index].value = TextEditingValue(
        text: cleaned,
        selection: const TextSelection.collapsed(offset: 1),
      );
      if (index < _digitCount - 1) _focusNodes[index + 1].requestFocus();
    }

    setState(() {});
  }

  void _onDigitKey(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _digitCtrls[index].text.isEmpty &&
        index > 0) {
      _focusNodes[index - 1].requestFocus();
      _digitCtrls[index - 1].clear();
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _onDigitChanged(0, text);
  }

  void _clearDigits() {
    for (final c in _digitCtrls) {
      c.clear();
    }
    _focusNodes[0].requestFocus();
  }

  Future<void> _verify() async {
    if (!_codeComplete) {
      setState(() => _error = 'Ingresa los 6 dígitos del código.');
      return;
    }

    setState(() {
      _verifying = true;
      _error = null;
    });

    try {
      await widget.onVerify(_code);
      _timer?.cancel();
      final onSuccess = widget.onSuccess;
      if (mounted) Navigator.of(context).pop();
      Future.microtask(onSuccess);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _verifying = false;
      });
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
    });
    _clearDigits();

    try {
      final expiresInMinutes = await widget.onResend();
      final seconds = (expiresInMinutes ?? 0) * 60;
      setState(() {
        if (seconds > 0) _secondsRemaining = seconds;
        _error =
            'Nuevo código enviado. Revisa tu bandeja y la carpeta de spam.';
      });
      _startTimer();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _verifying || _resending;
    final fieldsEnabled = !busy && !_isExpired;

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
      ),
      titlePadding: AppTheme.dialogTitlePadding,
      contentPadding: AppTheme.dialogContentPadding,
      actionsPadding: AppTheme.dialogActionsPadding,
      title: Text(widget.title, style: AppTheme.titleMedium),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Enviamos un código de 6 dígitos a:', style: AppTheme.bodySmall),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          Text(
            widget.destination,
            style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            'Revisa tu bandeja de entrada y la carpeta de spam.',
            style: AppTheme.captionStrong,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              _countdownText,
              style: AppTheme.captionStrong.copyWith(
                color: _isExpired
                    ? AppTheme.errorColor
                    : _secondsRemaining < 60
                    ? AppTheme.warningColor
                    : AppTheme.textSecondary,
              ),
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          Semantics(
            label: 'Ingresa el código de verificación de 6 caracteres',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(_digitCount, (i) {
                return OtpDigitBox(
                  controller: _digitCtrls[i],
                  focusNode: _focusNodes[i],
                  enabled: fieldsEnabled,
                  onChanged: (v) => _onDigitChanged(i, v),
                  onKeyEvent: (e) => _onDigitKey(i, e),
                );
              }),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: fieldsEnabled ? _pasteFromClipboard : null,
              icon: const Icon(
                LucideIcons.clipboardPaste,
                size: AppTheme.icon16,
              ),
              label: const Text('Pegar código'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          if (busy) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Center(
              child: Column(
                children: [
                  SizedBox(
                    width: AppTheme.scale(context, 24),
                    height: AppTheme.scale(context, 24),
                    child: const CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                  const Text('Un momento...', style: AppTheme.bodySmall),
                ],
              ),
            ),
          ] else if (_error != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            Semantics(
              liveRegion: true,
              child: Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing10),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.errorBackground,
                  border: Border.all(color: AppTheme.border),
                  borderRadius: BorderRadius.circular(AppTheme.radius6),
                ),
                child: Text(_error!, style: AppTheme.errorLabel),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : widget.onCancel,
          style: TextButton.styleFrom(foregroundColor: AppTheme.textSecondary),
          child: Text('Cancelar', style: AppTheme.dialogActionLabel),
        ),
        TextButton(
          onPressed: busy ? null : _resend,
          child: Text('Reenviar', style: AppTheme.dialogActionLabel),
        ),
        ElevatedButton(
          onPressed: busy || _isExpired || !_codeComplete ? null : _verify,
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.dialogButtonRadius),
            ),
          ),
          child: Text('Verificar', style: AppTheme.dialogActionLabel),
        ),
      ],
    );
  }
}
