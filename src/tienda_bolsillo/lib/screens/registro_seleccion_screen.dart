import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/registro_cliente_screen.dart';
import 'package:tienda_bolsillo/screens/registro_negocio_web_screen.dart';
import 'package:tienda_bolsillo/widgets/estado_chip.dart';
import 'package:tienda_bolsillo/widgets/icon_badge.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class RegistroSeleccionScreen extends StatelessWidget {
  const RegistroSeleccionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: AppBar(
        backgroundColor: AppTheme.white,
        title: Text('Crear cuenta', style: AppTheme.titleMedium),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing24),
            vertical: AppTheme.scale(context, AppTheme.spacing24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              Text(
                '¿Cómo quieres usar\ntienda bolsillo?',
                style: AppTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: AppTheme.scale(context, 40)),
              _RegistroOpcionCard(
                icon: LucideIcons.user,
                title: 'Soy Cliente',
                subtitle: 'Accede a productos y servicios cercanos a ti',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const RegistroClienteScreen(),
                  ),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
              _RegistroOpcionCard(
                icon: LucideIcons.store,
                title: 'Mi Negocio',
                subtitle:
                    'Ofrece tus productos o servicios a clientes cercanos',
                tag: 'Registro web',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const RegistroNegocioWebScreen(),
                  ),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, 32)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '¿Ya tienes cuenta?',
                    style: AppTheme.bodyMedium.copyWith(
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing6),
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Inicia sesión',
                      style: AppTheme.linkLabel,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RegistroOpcionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? tag;

  const _RegistroOpcionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.tag,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.borderRadius),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing20),
          vertical: AppTheme.scale(context, AppTheme.spacing20),
        ),
        decoration: BoxDecoration(
          color: AppTheme.white,
          borderRadius: BorderRadius.circular(AppTheme.borderRadius),
          border: Border.all(color: AppTheme.border),
          boxShadow: [
            BoxShadow(
              color: AppTheme.textPrimary.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            IconBadge(
              icon: icon,
              color: AppTheme.primaryColor,
              size: AppTheme.icon52,
              iconSize: AppTheme.icon28,
              alpha: 0.1,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing16)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: AppTheme.captionStrong.copyWith(
                            fontSize: AppTheme.scaleText(context, 16),
                          ),
                        ),
                      ),
                      if (tag != null) ...[
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        EstadoChip(label: tag!, color: AppTheme.primaryColor),
                      ],
                    ],
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
                  Text(subtitle, style: AppTheme.bodySmall),
                ],
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
            const Icon(
              LucideIcons.chevronRight,
              size: AppTheme.icon16,
              color: AppTheme.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
