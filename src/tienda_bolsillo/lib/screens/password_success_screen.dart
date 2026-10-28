import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class PasswordSuccessScreen extends StatelessWidget {
  const PasswordSuccessScreen({super.key});

  void _handleBackToLogin(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing18)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),

              Container(
                width: AppTheme.scale(context, 120),
                height: AppTheme.scale(context, 120),
                decoration: BoxDecoration(
                  color: AppTheme.successColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.checkCircle,
                  size: AppTheme.icon80,
                  color: AppTheme.successColor,
                ),
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

              Text(
                'Contraseña actualizada',
                style: AppTheme.titleLarge,
                textAlign: TextAlign.center,
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

              Text(
                'Tu contraseña ha sido actualizada exitosamente. Ya puedes iniciar sesión con tu nueva contraseña.',
                style: AppTheme.bodyMedium.copyWith(
                  color: AppTheme.textSecondary,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24) * 2),

              CustomButton(
                text: 'Volver al inicio de sesión',
                onPressed: () => _handleBackToLogin(context),
                trailingIcon: const Icon(
                  LucideIcons.logIn,
                  color: AppTheme.white,
                  size: AppTheme.icon20,
                ),
              ),

              const Spacer(),

              Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing12),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(AppTheme.borderRadius),
                  border: Border.all(
                    color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.info,
                      color: AppTheme.primaryColor,
                      size: AppTheme.icon20,
                    ),
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    Expanded(
                      child: Text(
                        'Por seguridad, todas tus sesiones activas han sido cerradas.',
                        textAlign: TextAlign.justify,
                        style: AppTheme.caption.copyWith(
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
