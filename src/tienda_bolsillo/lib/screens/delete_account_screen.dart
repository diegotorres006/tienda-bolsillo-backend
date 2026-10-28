import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/login_screen.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

enum _AccountRole { cliente, proveedor }

class DeleteAccountScreen extends StatefulWidget {
  final _AccountRole _role;

  const DeleteAccountScreen.cliente({super.key}) : _role = _AccountRole.cliente;

  const DeleteAccountScreen.proveedor({super.key})
    : _role = _AccountRole.proveedor;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  bool _isLoading = false;

  bool get _esProveedor => widget._role == _AccountRole.proveedor;

  List<String> get _alEliminarItems => _esProveedor
      ? const [
          'Tu perfil, tu negocio y tus datos personales serán anonimizados.',
          'Tus ofertas sin adjudicar se cancelarán automáticamente '
              '(se avisa a los clientes afectados).',
          'Perderás el acceso definitivo a la plataforma.',
          'Tu historial de ventas y transacciones se conservará de forma anónima.',
          'No podrás recuperar tu cuenta una vez confirmada la eliminación.',
        ]
      : const [
          'Tu perfil y datos personales serán anonimizados.',
          'Tus pedidos activos se cancelarán automáticamente '
              '(se avisa a los negocios afectados).',
          'Perderás el acceso definitivo a la plataforma.',
          'Tu historial de pedidos y transacciones se conservará de forma anónima.',
          'No podrás recuperar tu cuenta una vez confirmada la eliminación.',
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

  Future<void> _handleDeleteAccount() async {
    final confirmed = await AppDialog.warn(
      context,
      title: '¿Eliminar tu cuenta?',
      message:
          'Esta acción es permanente e irreversible.\n\n'
          'Todos tus datos personales serán anonimizados y perderás el acceso definitivo a la plataforma.',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isLoading = true);

    try {
      await AuthServiceFactory.create().deleteAccount();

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
          title: 'No es posible eliminar la cuenta',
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
      appBar: const SimpleAppBar(title: 'Eliminar cuenta'),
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
                      color: AppTheme.errorColor.withValues(alpha: 0.10),
                    ),
                    child: Icon(
                      LucideIcons.trash2,
                      color: AppTheme.errorColor,
                      size: AppTheme.scale(context, AppTheme.icon36),
                    ),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
                Center(
                  child: Text(
                    '¿Quieres eliminar\ntu cuenta?',
                    textAlign: TextAlign.center,
                    style: AppTheme.titleLarge,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                Center(
                  child: Text(
                    'Esta acción es permanente e irreversible.',
                    textAlign: TextAlign.center,
                    style: AppTheme.bodyMuted,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, 32)),
                _SectionCard(
                  title: 'Al eliminar tu cuenta',
                  icon: LucideIcons.info,
                  iconColor: AppTheme.errorColor,
                  items: _alEliminarItems,
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
                _SectionCard(
                  title: 'No puedes eliminar tu cuenta si',
                  icon: LucideIcons.ban,
                  iconColor: AppTheme.warningColor,
                  items: _noPuedesItems,
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
                Center(
                  child: TextButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(ApiConfig.accountDeletionUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(
                      LucideIcons.externalLink,
                      size: AppTheme.icon16,
                    ),
                    label: const Text('Ver política de eliminación de cuenta'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.textSecondary,
                    ),
                  ),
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
                text: 'Eliminar mi cuenta',
                onPressed: _isLoading ? null : _handleDeleteAccount,
                isLoading: _isLoading,
                customColor: AppTheme.errorColor,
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
