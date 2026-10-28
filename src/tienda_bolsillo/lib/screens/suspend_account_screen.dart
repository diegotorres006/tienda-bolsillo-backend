import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/login_screen.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _AccountRole { cliente, proveedor }

class SuspendAccountScreen extends StatefulWidget {
  final _AccountRole _role;

  const SuspendAccountScreen.cliente({super.key})
    : _role = _AccountRole.cliente;

  const SuspendAccountScreen.proveedor({super.key})
    : _role = _AccountRole.proveedor;

  @override
  State<SuspendAccountScreen> createState() => _SuspendAccountScreenState();
}

class _SuspendAccountScreenState extends State<SuspendAccountScreen> {
  bool _isLoading = false;

  bool get _esProveedor => widget._role == _AccountRole.proveedor;

  // Mismas condiciones que AccountSuspensionService.suspend_account reusa
  // de AccountDeletionService.check_blocking_conditions -- ver el porqué en
  // delete_account_screen.dart.
  List<String> get _alSuspenderItems => _esProveedor
      ? const [
          'Dejarás de recibir notificaciones y mensajes.',
          'Tu negocio no aparecerá en los listados mientras esté pausada.',
          'Tus ofertas sin adjudicar se cancelarán automáticamente '
              '(se avisa a los clientes afectados).',
          'Conservas tu perfil, tus datos y todo tu historial.',
          'Para retomarla solo inicia sesión con tu correo y contraseña de siempre.',
        ]
      : const [
          'Dejarás de recibir notificaciones y mensajes.',
          'Tus pedidos activos se cancelarán automáticamente '
              '(se avisa a los negocios afectados).',
          'Conservas tu perfil, tus datos y todo tu historial.',
          'Para retomarla solo inicia sesión con tu correo y contraseña de siempre.',
        ];

  List<String> get _noPuedesItems => _esProveedor
      ? const [
          'Tienes transacciones pendientes de pago.',
          'Tienes una entrega en curso.',
          'Tienes ofertas ya elegidas por un cliente que está pagando '
              '(las que nadie eligió se cancelan solas).',
        ]
      : const [
          'Tienes transacciones pendientes de pago.',
          'Tienes una entrega en curso.',
        ];

  Future<void> _handleSuspendAccount() async {
    setState(() => _isLoading = true);

    try {
      await AuthServiceFactory.create().suspendAccount();

      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);

      if (e.statusCode == 409) {
        AppDialog.blocked(
          context,
          title: 'No es posible suspender la cuenta',
          message: e.message,
          icon: LucideIcons.triangleAlert,
          iconColor: AppTheme.warningColor,
        );
      } else {
        AppTheme.showErrorToast(context, e.message);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppTheme.showErrorToast(context, 'Error inesperado. Intenta nuevamente.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: const SimpleAppBar(title: 'Suspender cuenta'),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing24),
              AppTheme.scale(context, AppTheme.spacing24),
              AppTheme.scale(context, AppTheme.spacing24),
              AppTheme.scale(context, 120),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: AppTheme.scale(
                      context,
                      AppTheme.dialogLargeIconCircleSize,
                    ),
                    height: AppTheme.scale(
                      context,
                      AppTheme.dialogLargeIconCircleSize,
                    ),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.infoColor.withValues(alpha: 0.10),
                    ),
                    child: Icon(
                      LucideIcons.pause,
                      color: AppTheme.infoColor,
                      size: AppTheme.scale(context, AppTheme.icon36),
                    ),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
                Center(
                  child: Text(
                    '¿Quieres pausar\ntu cuenta?',
                    textAlign: TextAlign.center,
                    style: AppTheme.titleLarge,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                Center(
                  child: Text(
                    'Es reversible. Puedes volver cuando quieras.',
                    textAlign: TextAlign.center,
                    style: AppTheme.bodyMuted,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, 32)),
                _SectionCard(
                  title: 'Al suspender tu cuenta',
                  icon: LucideIcons.info,
                  iconColor: AppTheme.infoColor,
                  items: _alSuspenderItems,
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
                _SectionCard(
                  title: 'No puedes suspender tu cuenta si',
                  icon: LucideIcons.ban,
                  iconColor: AppTheme.warningColor,
                  items: _noPuedesItems,
                ),
              ],
            ),
          ),

          // Botón pegado al fondo
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing24),
                AppTheme.scale(context, AppTheme.spacing12),
                AppTheme.scale(context, AppTheme.spacing24),
                AppTheme.scale(context, 32),
              ),
              color: AppTheme.white,
              child: CustomButton(
                text: 'Suspender mi cuenta',
                onPressed: _isLoading ? null : _handleSuspendAccount,
                isLoading: _isLoading,
                customColor: AppTheme.infoColor,
                height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color iconColor;
  final List<String> items;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.radius12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: AppTheme.icon18),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              Text(title, style: AppTheme.label),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          ...items.map(
            (item) => Padding(
              padding: EdgeInsets.only(
                bottom: AppTheme.scale(context, AppTheme.spacing8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: EdgeInsets.only(
                      top: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    width: AppTheme.scale(context, AppTheme.spacing5),
                    height: AppTheme.scale(context, AppTheme.spacing5),
                    decoration: const BoxDecoration(
                      color: AppTheme.textSecondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
                  Expanded(child: Text(item, style: AppTheme.bodySmall)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
