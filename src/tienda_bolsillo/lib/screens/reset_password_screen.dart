import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/custom_text_field.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/login_logo.dart';
import 'package:tienda_bolsillo/controllers/reset_password_controller.dart';
import 'password_success_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ResetPasswordScreen extends StatefulWidget {
  final String code;

  const ResetPasswordScreen({required this.code, super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();
  late final ResetPasswordController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ResetPasswordController(code: widget.code);
    _controller.addListener(_onControllerUpdate);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    super.dispose();
  }

  void _onControllerUpdate() {
    setState(() {});
  }

  Future<void> _handleSave() async {
    if (_formKey.currentState?.validate() ?? false) {
      final success = await _controller.savePassword();

      if (mounted && success) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => const PasswordSuccessScreen(),
          ),
        );
      }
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
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

                const LoginLogo(),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

                Text(
                  'Nueva contraseña',
                  style: AppTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

                Text(
                  'Crea una contraseña segura para tu cuenta',
                  style: AppTheme.bodyMedium.copyWith(
                    color: AppTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

                CustomTextField(
                  label: 'Nueva contraseña',
                  hint: '••••••••',
                  focusNode: _passwordFocusNode,
                  obscureText: _controller.obscurePassword,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.next,
                  onChanged: _controller.updatePassword,
                  onSubmitted: (_) => _confirmPasswordFocusNode.requestFocus(),
                  trailingIcon: IconButton(
                    icon: Icon(
                      _controller.obscurePassword
                          ? LucideIcons.eye
                          : LucideIcons.eyeOff,
                      color: AppTheme.textSecondary,
                    ),
                    onPressed: _controller.togglePasswordVisibility,
                  ),
                  validator: (_) => _controller.getPasswordError(),
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

                _PasswordRequirement(
                  text: 'Mínimo 8 caracteres',
                  isValid: _controller.hasMinLength,
                ),
                _PasswordRequirement(
                  text: 'Al menos una letra mayúscula',
                  isValid: _controller.hasUpperCase,
                ),
                _PasswordRequirement(
                  text: 'Al menos una letra minúscula',
                  isValid: _controller.hasLowerCase,
                ),
                _PasswordRequirement(
                  text: 'Al menos un número',
                  isValid: _controller.hasNumber,
                ),
                _PasswordRequirement(
                  text: 'Al menos un carácter especial (!@#%...)',
                  isValid: _controller.hasSpecialChar,
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),

                CustomTextField(
                  label: 'Confirmar contraseña',
                  hint: '••••••••',

                  focusNode: _confirmPasswordFocusNode,
                  obscureText: _controller.obscureConfirmPassword,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  onChanged: _controller.updateConfirmPassword,
                  onSubmitted: (_) => _handleSave(),
                  trailingIcon: IconButton(
                    icon: Icon(
                      _controller.obscureConfirmPassword
                          ? LucideIcons.eye
                          : LucideIcons.eyeOff,
                      color: AppTheme.textSecondary,
                    ),
                    onPressed: _controller.toggleConfirmPasswordVisibility,
                  ),
                  validator: (_) => _controller.getConfirmPasswordError(),
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

                if (_controller.confirmPassword.isNotEmpty)
                  _PasswordRequirement(
                    text: 'Las contraseñas coinciden',
                    isValid: _controller.passwordsMatch,
                  ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

                CustomButton(
                  text: 'Guardar contraseña',
                  onPressed: _controller.canSubmit ? _handleSave : null,
                  isLoading: _controller.isLoading,
                  trailingIcon: !_controller.isLoading
                      ? const Icon(
                          LucideIcons.checkCircle,
                          color: AppTheme.white,
                          size: AppTheme.icon20,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PasswordRequirement extends StatelessWidget {
  final String text;
  final bool isValid;

  const _PasswordRequirement({required this.text, required this.isValid});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing3),
      ),
      child: Row(
        children: [
          Icon(
            isValid ? LucideIcons.checkCircle : LucideIcons.circle,
            size: AppTheme.icon16,
            color: isValid ? AppTheme.successColor : AppTheme.textSecondary,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Expanded(
            child: Text(
              text,
              style: AppTheme.caption.copyWith(
                color: isValid ? AppTheme.successColor : AppTheme.textSecondary,
                fontWeight: isValid ? FontWeight.w500 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
