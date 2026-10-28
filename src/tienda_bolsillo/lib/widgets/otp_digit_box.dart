import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class OtpDigitBox extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final void Function(KeyEvent event)? onKeyEvent;

  const OtpDigitBox({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    this.enabled = true,
    this.onKeyEvent,
  });

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      textAlign: TextAlign.center,
      keyboardType: TextInputType.text,
      style: AppTheme.titleLarge,
      decoration: InputDecoration(
        counterText: '',
        contentPadding: EdgeInsets.zero,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          borderSide: BorderSide(color: AppTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          borderSide: BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          borderSide: const BorderSide(color: AppTheme.primaryColor, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          borderSide: BorderSide(color: AppTheme.border),
        ),
        filled: true,
        fillColor: enabled ? AppTheme.white : AppTheme.surfaceSubtle,
      ),
      onChanged: onChanged,
    );

    return SizedBox(
      width: AppTheme.scale(context, 42),
      height: AppTheme.scale(context, 50),
      child: onKeyEvent == null
          ? field
          : KeyboardListener(
              focusNode: FocusNode(),
              onKeyEvent: onKeyEvent!,
              child: field,
            ),
    );
  }
}
