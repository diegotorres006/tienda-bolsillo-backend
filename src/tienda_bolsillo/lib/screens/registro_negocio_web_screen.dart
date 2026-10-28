import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_card.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/icon_badge.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';

/// El registro de negocios ya no se hace en la app móvil: se solicita desde
/// el sitio web y, una vez aprobado por soporte, el tendero recibe sus
/// credenciales por correo y entra aquí con "Iniciar sesión". El sitio se
/// menciona como texto, sin enlace (la app no abre enlaces a la web salvo
/// los legales).
class RegistroNegocioWebScreen extends StatelessWidget {
  const RegistroNegocioWebScreen({super.key});

  static const String sitioWeb = 'tiendabolsillo.com';

  static const _pasos = [
    'Desde el navegador de tu computador o celular, ingresa a $sitioWeb.',
    'Elige la opción para registrar tu negocio y completa el formulario con '
        'los datos del negocio y de su representante.',
    'Ten a mano tu RUC, la cédula del representante, un certificado '
        'bancario y fotos de tu local para adjuntarlos.',
    'Nuestro equipo de soporte revisará tu solicitud.',
    'Si se aprueba, recibirás en tu correo el usuario y la contraseña para '
        'iniciar sesión en esta app.',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: const SimpleAppBar(title: 'Registrar mi negocio'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: IconBadge(
                  icon: LucideIcons.store,
                  color: AppTheme.primaryColor,
                  size: AppTheme.icon52,
                  iconSize: AppTheme.icon28,
                  alpha: 0.1,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
              Text(
                'El registro de negocios se realiza en nuestro sitio web',
                style: AppTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
              AppCard(
                child: Padding(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing16),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < _pasos.length; i++) ...[
                        if (i > 0)
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                        _Paso(numero: i + 1, texto: _pasos[i]),
                      ],
                    ],
                  ),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
              CustomButton(
                text: 'Ya tengo mis credenciales',
                onPressed: () =>
                    Navigator.of(context).popUntil((route) => route.isFirst),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Paso extends StatelessWidget {
  final int numero;
  final String texto;

  const _Paso({required this.numero, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: AppTheme.scale(context, 12),
          backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.1),
          child: Text(
            '$numero',
            style: AppTheme.captionStrong.copyWith(
              color: AppTheme.primaryColor,
            ),
          ),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
        Expanded(child: Text(texto, style: AppTheme.bodyMedium)),
      ],
    );
  }
}
