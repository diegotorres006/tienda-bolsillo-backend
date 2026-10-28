import 'package:flutter/material.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/login_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class UpdateRequiredScreen extends StatelessWidget {
  final String? details;

  const UpdateRequiredScreen({super.key, this.details});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing18),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.downloadCloud,
                  size: AppTheme.icon74,
                  color: AppTheme.primaryColor,
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                Text(
                  'Actualizacion requerida',
                  style: AppTheme.titleLarge.copyWith(
                    color: AppTheme.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Text(
                  'Necesitas actualizar la aplicacion para poder seguir usandola.',
                  style: AppTheme.bodyMedium.copyWith(
                    color: AppTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (details != null && details!.trim().isNotEmpty) ...[
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(
                      AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.errorBackground,
                      borderRadius: BorderRadius.circular(
                        AppTheme.borderRadiusSmall,
                      ),
                    ),
                    child: Text(
                      details!,
                      style: AppTheme.caption.copyWith(
                        color: AppTheme.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                        (route) => false,
                      );
                    },
                    child: const Text('Volver al inicio'),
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
