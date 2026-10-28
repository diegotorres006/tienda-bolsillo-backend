import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/service/store_member_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';

/// Pantalla pública (sin sesión) abierta desde el link de invitación
/// `tiendabolsillo://activar-sucursal?token=...`; crea la cuenta del local.
class ActivarSucursalScreen extends StatefulWidget {
  final String token;

  const ActivarSucursalScreen({super.key, required this.token});

  @override
  State<ActivarSucursalScreen> createState() => _ActivarSucursalScreenState();
}

class _ActivarSucursalScreenState extends State<ActivarSucursalScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _aceptaTerminos = false;
  bool _busy = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _activar() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_aceptaTerminos) {
      await AppDialog.blocked(
        context,
        title: 'Falta aceptar los términos',
        message:
            'Debes aceptar los términos y el uso de datos para activar la cuenta.',
      );
      return;
    }

    setState(() => _busy = true);
    try {
      await StoreMemberService.activate(
        token: widget.token,
        password: _passwordController.text,
        aceptaTerminos: _aceptaTerminos,
        aceptaUsoDatos: _aceptaTerminos,
      );
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'Cuenta activada',
        message:
            'Ya puedes iniciar sesión con tu correo y la contraseña que creaste.',
      );
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
    } on StoreMemberException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo activar',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(title: const Text('Activar cuenta de sucursal')),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing20)),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                LucideIcons.store,
                size: AppTheme.icon48,
                color: AppTheme.primaryColor,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              Text(
                'Crea tu contraseña para empezar a atender los pedidos de tu local.',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 15),
                  color: AppTheme.textSecondary,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              TextFormField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Contraseña'),
                validator: (value) {
                  if (value == null || value.length < 8) {
                    return 'Mínimo 8 caracteres';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              TextFormField(
                controller: _confirmController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirmar contraseña',
                ),
                validator: (value) {
                  if (value != _passwordController.text) {
                    return 'Las contraseñas no coinciden';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _aceptaTerminos,
                onChanged: (value) =>
                    setState(() => _aceptaTerminos = value ?? false),
                title: const Text('Acepto los términos y el uso de datos'),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              CustomButton(
                text: 'Activar cuenta',
                isLoading: _busy,
                onPressed: _activar,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
