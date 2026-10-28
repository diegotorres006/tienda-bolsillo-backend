import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/delete_account_screen.dart';
import 'package:tienda_bolsillo/screens/suspend_account_screen.dart';
import 'package:tienda_bolsillo/widgets/app_card.dart';
import 'package:tienda_bolsillo/widgets/icon_action_tile.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _AccountRole { cliente, proveedor }

/// Agrupa las opciones de "Suspender cuenta" y "Eliminar cuenta".
class AccountManagementScreen extends StatelessWidget {
  final _AccountRole _role;

  const AccountManagementScreen.cliente({super.key})
    : _role = _AccountRole.cliente;

  const AccountManagementScreen.proveedor({super.key})
    : _role = _AccountRole.proveedor;

  bool get _esProveedor => _role == _AccountRole.proveedor;

  Widget _divider() => const Divider(
    height: 1,
    color: AppTheme.border,
    indent: 16,
    endIndent: 16,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const SimpleAppBar(title: 'Gestión de cuentas'),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing20),
            vertical: AppTheme.scale(context, AppTheme.spacing16),
          ),
          child: AppCard(
            child: Column(
              children: [
                IconActionTile(
                  icon: LucideIcons.pause,
                  label: 'Suspender cuenta',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _esProveedor
                          ? const SuspendAccountScreen.proveedor()
                          : const SuspendAccountScreen.cliente(),
                    ),
                  ),
                ),
                _divider(),
                IconActionTile(
                  icon: LucideIcons.trash2,
                  label: 'Eliminar cuenta',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _esProveedor
                          ? const DeleteAccountScreen.proveedor()
                          : const DeleteAccountScreen.cliente(),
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
