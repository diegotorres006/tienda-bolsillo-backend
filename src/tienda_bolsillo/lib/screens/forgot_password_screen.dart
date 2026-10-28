import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/custom_text_field.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/controllers/forgot_password_controller.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'otp_verification_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierFocusNode = FocusNode();
  late final ForgotPasswordController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ForgotPasswordController();
    _controller.addListener(_onControllerUpdate);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    _identifierFocusNode.dispose();
    super.dispose();
  }

  void _onControllerUpdate() {
    setState(() {});
  }

  Future<void> _handleSubmit() async {
    if (_formKey.currentState?.validate() ?? false) {
      final success = await _controller.sendRecoveryCode();

      if (mounted && success) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                OtpVerificationScreen(identifier: _controller.identifier),
          ),
        );
      } else if (mounted &&
          (_controller.errorMessage ?? '').contains('no está registrado')) {
        await AppDialog.blocked(
          context,
          title: 'Correo no registrado',
          message:
              'El correo que ingresaste no está registrado. Prueba con otro.',
        );
      }
    }
  }

  void _handleBackToLogin() {
    Navigator.pop(context);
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
          onPressed: _handleBackToLogin,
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

                Center(
                  child: Text(
                    'tienda bolsillo',
                    style: AppTheme.displayTitle(
                      fontSize: AppTheme.tiendaBolsilloTitleFontSize,
                    ),
                  ),
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

                Center(
                  child: Image.asset(
                    'lib/assets/logo.png',
                    width: AppTheme.logoSizeMax,
                    height: AppTheme.logoSizeMax,
                    fit: BoxFit.contain,
                  ),
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

                Text(
                  '¿Olvidaste tu contraseña?',
                  style: AppTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

                Text(
                  'Ingresa tu email de registro y te enviaremos un código de verificación.',
                  style: AppTheme.bodyMedium.copyWith(
                    color: AppTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

                CustomTextField(
                  label: 'Email:',
                  hint: 'micorreo@email.com',
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  focusNode: _identifierFocusNode,
                  onChanged: _controller.updateIdentifier,
                  onSubmitted: (_) => _handleSubmit(),
                  validator: (_) => _controller.getIdentifierError(),
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

                CustomButton(
                  text: 'Solicitar código',
                  onPressed: _controller.canSubmit ? _handleSubmit : null,
                  isLoading: _controller.isLoading,
                  trailingIcon: !_controller.isLoading
                      ? const Icon(
                          LucideIcons.chevronRight,
                          color: AppTheme.white,
                          size: AppTheme.icon20,
                        )
                      : null,
                ),

                SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),

                Center(
                  child: TextButton(
                    onPressed: _handleBackToLogin,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.chevronLeft,
                          size: AppTheme.icon16,
                          color: AppTheme.primaryColor,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing6),
                        ),
                        Text(
                          'Volver al inicio de sesión',
                          style: AppTheme.linkLabel.copyWith(
                            color: AppTheme.primaryColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
