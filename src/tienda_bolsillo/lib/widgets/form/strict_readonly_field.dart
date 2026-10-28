import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class StrictReadOnlyField extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;

  const StrictReadOnlyField({
    super.key,
    required this.label,
    required this.value,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      initialValue: value,
      readOnly: true,
      style: const TextStyle(
        color: AppTheme.overlayStrong,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppTheme.textSecondary),
        prefixIcon: icon != null
            ? Icon(icon, color: AppTheme.textTertiary)
            : null,
        filled: true,
        fillColor: AppTheme.surfaceSubtle,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius8),
          borderSide: BorderSide.none,
        ),
        suffixIcon: const Icon(
          LucideIcons.lock,
          color: AppTheme.textSecondary,
          size: AppTheme.icon16,
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing16),
          vertical: AppTheme.scale(context, AppTheme.spacing14),
        ),
      ),
    );
  }
}
