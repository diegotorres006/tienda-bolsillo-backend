import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class CustomTextField extends StatelessWidget {
  final List<TextInputFormatter>? inputFormatters;

  final String? label;
  final String? hint;

  final TextEditingController? controller;
  final String? Function(String?)? validator;

  final bool enabled;

  final bool readOnly;

  final bool required;

  final TextInputType keyboardType;

  final TextInputAction textInputAction;

  final bool obscureText;

  final Widget? leadingIcon;

  final Widget? trailingIcon;

  final void Function(String)? onChanged;

  final void Function(String)? onSubmitted;

  final void Function()? onTap;

  final FocusNode? focusNode;

  final int? maxLines;

  final int? maxLength;

  const CustomTextField({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.validator,
    this.enabled = true,
    this.readOnly = false,
    this.required = false,
    this.keyboardType = TextInputType.text,
    this.textInputAction = TextInputAction.next,
    this.obscureText = false,
    this.leadingIcon,
    this.trailingIcon,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.focusNode,
    this.maxLines = 1,
    this.maxLength,
    this.inputFormatters,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(label!, style: AppTheme.captionStrong),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
        ],
        TextFormField(
          controller: controller,
          focusNode: focusNode,
          validator: validator,
          enabled: enabled,
          readOnly: readOnly,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          obscureText: obscureText,
          onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          onTap: onTap,
          maxLines: obscureText ? 1 : maxLines,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          style: AppTheme.bodyMedium,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: leadingIcon,
            suffixIcon: trailingIcon,
            counterText: '',
          ),
        ),
      ],
    );
  }
}
