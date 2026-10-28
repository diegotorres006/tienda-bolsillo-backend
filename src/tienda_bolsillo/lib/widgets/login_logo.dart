import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class LoginLogo extends StatelessWidget {
  const LoginLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'tienda bolsillo',
          style: AppTheme.displayTitle(
            fontSize: AppTheme.tiendaBolsilloTitleFontSize,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),
        Image.asset(
          'lib/assets/logo.png',
          width: AppTheme.logoSizeMax,
          height: AppTheme.logoSizeMax,
          fit: BoxFit.contain,
        ),
      ],
    );
  }
}
