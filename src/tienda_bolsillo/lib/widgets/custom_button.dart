import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class CustomButton extends StatelessWidget {
  final String text;

  final VoidCallback? onPressed;

  final bool isLoading;

  final bool isDisabled;

  final ButtonVariant variant;

  final Color? customColor;

  final Widget? leadingIcon;

  final Widget? trailingIcon;

  final double? width;

  final double? height;

  final bool boldText;

  const CustomButton({
    super.key,
    required this.text,
    this.onPressed,
    this.isLoading = false,
    this.isDisabled = false,
    this.variant = ButtonVariant.primary,
    this.leadingIcon,
    this.trailingIcon,
    this.width,
    this.height,
    this.customColor,
    this.boldText = false,
  });

  @override
  Widget build(BuildContext context) {
    final isEnabled = !isLoading && !isDisabled && onPressed != null;

    final backgroundColor =
        customColor ??
        (variant == ButtonVariant.primary
            ? AppTheme.primaryColor
            : variant == ButtonVariant.green
            ? AppTheme.secondaryColor
            : AppTheme.errorBackground);

    final textColor = customColor != null
        ? AppTheme.white
        : (variant == ButtonVariant.primary || variant == ButtonVariant.green
              ? AppTheme.white
              : AppTheme.textSecondary);

    final buttonContent = isLoading
        ? SizedBox(
            height: AppTheme.scale(context, 20),
            width: AppTheme.scale(context, 20),
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(
                variant == ButtonVariant.primary
                    ? AppTheme.white
                    : AppTheme.primaryColor,
              ),
            ),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leadingIcon != null) ...[
                leadingIcon!,
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
              ],
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: AppTheme.buttonLabel.copyWith(
                    fontFamily: AppTheme.fontFamily,
                    color: textColor,
                    fontWeight: boldText ? FontWeight.w900 : FontWeight.w600,
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                trailingIcon!,
              ],
            ],
          );

    return ElevatedButton(
      onPressed: isEnabled ? onPressed : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: isEnabled ? backgroundColor : AppTheme.border,
        foregroundColor: textColor,
        elevation: 0,
        minimumSize: Size(
          width ?? double.infinity,
          height ?? AppTheme.scale(context, AppTheme.buttonHeight),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.borderRadiusLarge),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing18),
          vertical: AppTheme.scale(context, AppTheme.spacing12),
        ),
      ),
      child: buttonContent,
    );
  }
}

enum ButtonVariant { primary, secondary, green }
