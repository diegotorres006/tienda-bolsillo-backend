import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/store_member_model.dart';
import 'package:tienda_bolsillo/service/store_member_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';

/// "Dueño + miembros invitados" (Fase 2 / HU-2a): invita, revoca o resetea
/// la contraseña de la cuenta delegada de un local concreto. Un local admite
/// un solo miembro activo a la vez -- reemplazar operador es revocar +
/// reinvitar, no hay edición de "empleados".
class GestionMiembroLocalScreen extends StatefulWidget {
  final Store store;

  const GestionMiembroLocalScreen({super.key, required this.store});

  @override
  State<GestionMiembroLocalScreen> createState() =>
      _GestionMiembroLocalScreenState();
}

class _GestionMiembroLocalScreenState extends State<GestionMiembroLocalScreen> {
  late final StoreMemberService _service;
  Future<StoreMemberStatus>? _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _service = StoreMemberService();
    _load();
  }

  void _load() {
    setState(() {
      _future = _service.getStatus(widget.store.id);
    });
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final email = await _promptEmail();
    if (email == null || email.trim().isEmpty) return;

    setState(() => _busy = true);
    try {
      await _service.inviteMember(widget.store.id, email.trim());
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'Invitación enviada',
        message:
            'Le enviamos un correo a $email para que active su cuenta y '
            'atienda los pedidos de ${widget.store.nombreMostrado}.',
      );
      _load();
    } on StoreMemberException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo invitar',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _promptEmail() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Invitar a operar este local'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.emailAddress,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'correo@ejemplo.com'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Invitar'),
          ),
        ],
      ),
    );
  }

  Future<void> _revoke() async {
    final confirmado = await AppDialog.confirm(
      context,
      title: 'Revocar acceso',
      message:
          'La cuenta de este local no podrá volver a iniciar sesión hasta '
          'que la invites de nuevo. Esto no borra sus ofertas ya enviadas.',
      confirmLabel: 'Revocar',
    );
    if (!confirmado) return;

    setState(() => _busy = true);
    try {
      await _service.revokeMember(widget.store.id);
      _load();
    } on StoreMemberException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo revocar',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    setState(() => _busy = true);
    try {
      final result = await _service.resetMemberPassword(widget.store.id);
      if (!mounted) return;
      await _showResetCode(result.code);
    } on StoreMemberException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo generar el código',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showResetCode(String code) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Código de restablecimiento'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Comparte este código con el operador por WhatsApp o en '
              'persona. Válido por 60 minutos y cierra su sesión activa.',
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            SelectableText(
              code,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 28),
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              Navigator.pop(ctx);
            },
            child: const Text('Copiar y cerrar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: Text(widget.store.nombreMostrado),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: FutureBuilder<StoreMemberStatus>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                '${snapshot.error}',
                style: const TextStyle(color: AppTheme.errorColor),
              ),
            );
          }

          final status = snapshot.data!;
          return Padding(
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing16),
            ),
            child: status.miembro != null
                ? _MiembroActivoView(
                    miembro: status.miembro!,
                    busy: _busy,
                    onRevoke: _revoke,
                    onResetPassword: _resetPassword,
                  )
                : status.invitacion != null
                ? _InvitacionPendienteView(
                    invitacion: status.invitacion!,
                    busy: _busy,
                    onReenviar: _invite,
                  )
                : _SinCuentaView(busy: _busy, onInvitar: _invite),
          );
        },
      ),
    );
  }
}

class _SinCuentaView extends StatelessWidget {
  final bool busy;
  final VoidCallback onInvitar;

  const _SinCuentaView({required this.busy, required this.onInvitar});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          LucideIcons.userPlus,
          size: AppTheme.icon32,
          color: AppTheme.textSecondary,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        Text(
          'Este local todavía no tiene una cuenta propia. Invita a quien lo '
          'va a operar para que inicie sesión desde su propio celular.',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            color: AppTheme.textSecondary,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
        CustomButton(
          text: 'Invitar a operar este local',
          isLoading: busy,
          onPressed: onInvitar,
        ),
      ],
    );
  }
}

class _InvitacionPendienteView extends StatelessWidget {
  final StoreMemberInvitation invitacion;
  final bool busy;
  final VoidCallback onReenviar;

  const _InvitacionPendienteView({
    required this.invitacion,
    required this.busy,
    required this.onReenviar,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          LucideIcons.mailQuestion,
          size: AppTheme.icon32,
          color: AppTheme.warningColor,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        Text(
          invitacion.expirada
              ? 'La invitación a ${invitacion.email} expiró.'
              : 'Invitación pendiente para ${invitacion.email}.',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            color: AppTheme.textSecondary,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
        CustomButton(
          text: 'Reenviar invitación',
          isLoading: busy,
          onPressed: onReenviar,
        ),
      ],
    );
  }
}

class _MiembroActivoView extends StatelessWidget {
  final StoreMember miembro;
  final bool busy;
  final VoidCallback onRevoke;
  final VoidCallback onResetPassword;

  const _MiembroActivoView({
    required this.miembro,
    required this.busy,
    required this.onRevoke,
    required this.onResetPassword,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          LucideIcons.userCheck,
          size: AppTheme.icon32,
          color: AppTheme.successColor,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        Text(
          'Cuenta activa: ${miembro.email}',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
        CustomButton(
          text: 'Generar código de restablecimiento',
          isLoading: busy,
          onPressed: onResetPassword,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        CustomButton(
          text: 'Revocar acceso',
          customColor: AppTheme.errorColor,
          isLoading: busy,
          onPressed: onRevoke,
        ),
      ],
    );
  }
}
