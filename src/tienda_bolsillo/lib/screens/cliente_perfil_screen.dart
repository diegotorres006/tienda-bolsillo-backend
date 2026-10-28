import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app/routes.dart';
import '../config/theme/app_theme.dart';
import '../models/cliente_model.dart';
import '../models/enums.dart';
import '../service/battery_optimization_service.dart';
import '../service/chat_service.dart';
import '../service/cliente_service.dart';
import '../utils/logout_helper.dart';
import '../widgets/user_avatar.dart';
import '../widgets/app_card.dart';
import '../widgets/app_dialog.dart';
import '../widgets/icon_action_tile.dart';
import '../widgets/font_picker_sheet.dart';
import '../widgets/circle_icon_badge.dart';
import 'account_management_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ClientePerfilScreen extends StatefulWidget {
  const ClientePerfilScreen({super.key});

  @override
  State<ClientePerfilScreen> createState() => _ClientePerfilScreenState();
}

class _ClientePerfilScreenState extends State<ClientePerfilScreen> {
  final _service = ClienteService();
  ClientePublicResponse? _cliente;
  bool _loading = true;
  Uint8List? _avatarBytes;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _avatarBytes = null;
    });
    try {
      final c = await _service.getAuthenticatedCustomer();
      if (!mounted) return;
      setState(() {
        _cliente = c;
        _loading = false;
      });
      if (c.fotoPerfilId != null) {
        final bytes = await _service.getImageBytes(c.fotoPerfilId!);
        if (mounted && bytes != null) {
          setState(() => _avatarBytes = bytes);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String _buildNombreCompleto(ClientePublicResponse c) {
    final partes = <String>[];
    if (c.primerNombre?.isNotEmpty == true) partes.add(c.primerNombre!);
    if (c.segundoNombre?.isNotEmpty == true) partes.add(c.segundoNombre!);
    if (c.apellidoPaterno?.isNotEmpty == true) partes.add(c.apellidoPaterno!);
    if (c.apellidoMaterno?.isNotEmpty == true) partes.add(c.apellidoMaterno!);
    return partes.isNotEmpty ? partes.join(' ') : 'Cliente';
  }

  Widget _divider() => const Divider(
    height: 1,
    color: AppTheme.border,
    indent: 16,
    endIndent: 16,
  );

  /// Reintento manual: por si el usuario rechazó el pedido automático al
  /// entrar por primera vez, o cambió de opinión más tarde.
  Future<void> _requestBatteryExemption(BuildContext context) async {
    final granted = await BatteryOptimizationService.requestExemptionManually();
    if (!context.mounted) return;
    if (granted) {
      await AppDialog.success(
        context,
        title: 'Listo',
        message: 'Tienda Bolsillo ya está excluida del ahorro de batería.',
      );
    } else {
      await AppDialog.blocked(
        context,
        title: 'No se activó',
        message:
            'Activalo manualmente desde Ajustes del sistema > Batería para '
            'recibir notificaciones y llamadas a tiempo con la app cerrada.',
      );
    }
  }

  Widget _estadoBadge(EstadoClienteEnum estado) {
    final Color color;
    final String label;
    switch (estado) {
      case EstadoClienteEnum.activo:
        color = AppTheme.secondaryColor;
        label = 'Activo';
      case EstadoClienteEnum.inactivo:
        color = AppTheme.textSecondary;
        label = 'Inactivo';
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: AppTheme.scale(context, 7),
          height: AppTheme.scale(context, 7),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 12),
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
        vertical: AppTheme.scale(context, 13),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppTheme.bodyMuted),
          Text(value, style: AppTheme.label),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _cliente;

    return Scaffold(
      backgroundColor: AppTheme.white,
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Header horizontal (con retroceso a la derecha) ─────
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        AppTheme.scale(context, AppTheme.spacing15),
                        AppTheme.scale(context, AppTheme.spacing6),
                        AppTheme.scale(context, AppTheme.spacing15),
                        AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      decoration: const BoxDecoration(color: AppTheme.white),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (Navigator.canPop(context))
                            IconButton(
                              icon: const CircleIconBadge(
                                child: Icon(
                                  LucideIcons.chevronLeft,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              tooltip: 'Volver',
                              onPressed: () => Navigator.pop(context),
                            ),
                          UserAvatar(
                            initials: c?.iniciales ?? 'C',
                            imageBytes: _avatarBytes,
                            radius: AppTheme.scale(context, 34),
                          ),
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing16),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c != null
                                      ? _buildNombreCompleto(c)
                                      : 'Cliente',
                                  style: AppTheme.titleSmall,
                                ),
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                                _estadoBadge(
                                  c?.estado ?? EstadoClienteEnum.inactivo,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ── Opciones ───────────────────────────────────────────
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing20),
                      ),
                      child: AppCard(
                        child: Column(
                          children: [
                            if (c != null && c.edad != null) ...[
                              _infoRow('Edad', '${c.edad} años'),
                              _divider(),
                            ],
                            Consumer<ChatService>(
                              builder: (_, chatSvc, _) => IconActionTile(
                                icon: LucideIcons.messageSquareText,
                                label: 'Chats',
                                badge: chatSvc.unreadTotal,
                                onTap: () => Navigator.pushNamed(
                                  context,
                                  AppRoutes.chatList,
                                ),
                              ),
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.mapPin,
                              label: 'Mis direcciones',
                              onTap: () => Navigator.pushNamed(
                                context,
                                AppRoutes.clientAddresses,
                              ),
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.pencil,
                              label: 'Editar perfil',
                              onTap: () async {
                                await Navigator.pushNamed(
                                  context,
                                  AppRoutes.clientProfileEdit,
                                );
                                _loadProfile();
                              },
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.type,
                              label: 'Tipo de letra',
                              onTap: () => showFontPickerSheet(context),
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.batteryCharging,
                              label: 'Notificaciones confiables',
                              onTap: () => _requestBatteryExemption(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),

                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing20),
                      ),
                      child: AppCard(
                        child: Column(
                          children: [
                            // "Cambiar de cuenta" se quitó a propósito: el
                            // token FCM es por dispositivo, no por cuenta, y
                            // ese flujo dejaba dos cuentas registradas al
                            // mismo tiempo, rompiendo las notificaciones.
                            IconActionTile(
                              icon: LucideIcons.shieldUser,
                              label: 'Gestión de cuentas',
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const AccountManagementScreen.cliente(),
                                ),
                              ),
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.logOut,
                              label: 'Cerrar sesión',
                              onTap: () => showLogoutDialog(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
