import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class DescripcionEvidenciaViewerScreen extends StatelessWidget {
  final String texto;

  const DescripcionEvidenciaViewerScreen({super.key, required this.texto});

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing24),
                ),
                child: Text(
                  texto,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.white,
                    fontWeight: FontWeight.w800,
                    fontSize: AppTheme.scaleText(context, 20),
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ),

          // Mismo patrón que el botón de cerrar del visor de fotos
          Positioned(
            top: topPadding + AppTheme.scale(context, AppTheme.spacing8),
            right: AppTheme.scale(context, AppTheme.spacing12),
            child: Material(
              color: AppTheme.overlayMedium,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).pop(),
                child: Padding(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing9),
                  ),
                  child: Icon(
                    LucideIcons.x,
                    color: AppTheme.white,
                    size: AppTheme.icon20,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
