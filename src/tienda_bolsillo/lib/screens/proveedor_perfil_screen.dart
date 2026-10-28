import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app/routes.dart';
import '../config/flutter_plataform.dart';
import '../config/theme/app_theme.dart';
import '../models/calificacion_api_model.dart';
import '../models/cumplimiento_model.dart';
import '../models/enums.dart';
import '../models/proveedor_model.dart';
import '../service/battery_optimization_service.dart';
import '../service/calificacion_service.dart';
import '../service/chat_service.dart';
import '../service/proveedor_service.dart';
import '../utils/logout_helper.dart';
import '../widgets/user_avatar.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_card.dart';
import '../widgets/icon_action_tile.dart';
import '../widgets/icon_badge.dart';
import '../widgets/font_picker_sheet.dart';
import '../widgets/circle_icon_badge.dart';
import 'account_management_screen.dart';
import 'verificar_identidad_negocio_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ProveedorPerfilScreen extends StatefulWidget {
  const ProveedorPerfilScreen({super.key});

  @override
  State<ProveedorPerfilScreen> createState() => _ProveedorPerfilScreenState();
}

class _ProveedorPerfilScreenState extends State<ProveedorPerfilScreen> {
  final _service = ProveedorService();
  final _calificacionService = CalificacionService();
  ProveedorResponse? _proveedor;
  bool _loading = true;
  Uint8List? _avatarBytes;
  CalificacionPromedioResponse? _promedio;
  CumplimientoResponse? _cumplimiento;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadPromedio();
    _loadCumplimiento();
  }

  @override
  void dispose() {
    _service.dispose();
    _calificacionService.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _avatarBytes = null;
    });
    try {
      final p = await _service.getAuthenticatedProvider();
      if (!mounted) return;
      setState(() {
        _proveedor = p;
        _loading = false;
      });
      if (p.fotoPerfilId != null) {
        final bytes = await _service.getImageBytes(p.fotoPerfilId!);
        if (mounted && bytes != null) {
          setState(() => _avatarBytes = bytes);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // Igual que el promedio: si falla, el perfil sigue funcionando sin la
  // tarjeta de cumplimiento.
  Future<void> _loadCumplimiento() async {
    final cumplimiento = await _service.getMiCumplimiento();
    if (!mounted) return;
    setState(() => _cumplimiento = cumplimiento);
  }

  // Independiente de _loadProfile: si falla, el resto del perfil sigue
  // funcionando normalmente, simplemente no se muestra el badge de rating.
  Future<void> _loadPromedio() async {
    try {
      final promedio = await _calificacionService.getMiPromedio();
      if (!mounted) return;
      setState(() => _promedio = promedio);
    } catch (_) {}
  }

  String get _initials {
    final src = _proveedor?.razonSocial ?? _proveedor?.nombreComercial ?? 'PR';
    final words = src.trim().split(RegExp(r'\s+'));
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    }
    return src.isNotEmpty ? src[0].toUpperCase() : 'P';
  }

  /// El cliente ya ve este porcentaje en cada oferta y además decide el orden
  /// en que aparecen. Mostrarlo acá con el desglose es lo que lo vuelve
  /// accionable en vez de una nota que no dice qué corregir.
  Widget _buildCumplimientoCard(CumplimientoResponse cumplimiento) {
    final enGracia = cumplimiento.enGracia;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing15),
      ),
      child: AppCard(
        child: Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.badgeCheck,
                    size: AppTheme.scale(context, AppTheme.icon20),
                    color: AppTheme.secondaryColor,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                  Expanded(
                    child: Text('Cumplimiento', style: AppTheme.labelSmall),
                  ),
                  Text(
                    enGracia ? '—' : '${cumplimiento.porcentaje}%',
                    style: AppTheme.titleSmall.copyWith(
                      color: AppTheme.secondaryColor,
                    ),
                  ),
                ],
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
              Text(
                enGracia
                    ? 'Te faltan ${cumplimiento.pedidosParaSalirDeGracia} pedidos '
                          'para que tu cumplimiento empiece a contar'
                    : 'Sobre ${cumplimiento.totalEvaluados} pedidos · mientras más '
                          'alto, antes aparecen tus ofertas',
                style: AppTheme.captionStrong.copyWith(
                  color: AppTheme.textSecondary,
                ),
              ),
              if (!enGracia && cumplimiento.tieneFallos) ...[
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
                Text('Lo que te resta puntos:', style: AppTheme.labelSmall),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
                if (cumplimiento.noConfirmados > 0)
                  _cumplimientoFallo(
                    '${cumplimiento.noConfirmados} pedidos que no confirmaste a tiempo',
                  ),
                if (cumplimiento.entregasCanceladas > 0)
                  _cumplimientoFallo(
                    '${cumplimiento.entregasCanceladas} entregas canceladas',
                  ),
                if (cumplimiento.disputasPerdidas > 0)
                  _cumplimientoFallo(
                    '${cumplimiento.disputasPerdidas} reclamos resueltos a favor del cliente',
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _cumplimientoFallo(String texto) => Padding(
    padding: EdgeInsets.only(top: AppTheme.scale(context, AppTheme.spacing2)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('·  ', style: AppTheme.bodySmall),
        Expanded(child: Text(texto, style: AppTheme.bodySmall)),
      ],
    ),
  );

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

  Widget _estadoBadge(EstadoProveedorEnum estado) {
    final Color color;
    final String label;
    switch (estado) {
      case EstadoProveedorEnum.activo:
        color = AppTheme.secondaryColor;
        label = 'Activo';
      case EstadoProveedorEnum.pendiente:
        color = AppTheme.warningColor;
        label = 'Pendiente';
      case EstadoProveedorEnum.perfilIncompleto:
        color = AppTheme.warningColor;
        label = 'Perfil incompleto';
      case EstadoProveedorEnum.inactivo:
        color = AppTheme.errorColor;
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

  // Nivel 0 (PERFIL_INCOMPLETO) o Nivel 1 en revisión (PENDIENTE): el
  // negocio ya navega y ve pedidos de su categoría, pero no puede ofertar,
  // cobrar ni entregar hasta que soporte apruebe su verificación
  // (require_proveedor_nivel1_aprobado en el backend).
  Widget _buildNivelBanner(ProveedorResponse p) {
    final estado = p.estado;
    final incompleto = estado == EstadoProveedorEnum.perfilIncompleto;
    final color = AppTheme.infoColor;
    final title = incompleto
        ? 'Completa la verificación de tu negocio'
        : 'Tu negocio está en revisión';
    final message = incompleto
        ? 'Aún no puedes ofertar, cobrar ni entregar. Sube tu RUC/cédula y '
              'documentos para que soporte revise tu negocio.'
        : 'Soporte está revisando tus datos. Te avisaremos apenas puedas '
              'ofertar, cobrar y entregar.';

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing20),
      ),
      child: Material(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
          onTap: incompleto
              ? () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          VerificarIdentidadNegocioScreen(proveedor: p),
                    ),
                  );
                  _loadProfile();
                }
              : null,
          child: Container(
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing14),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
              border: Border.all(color: color.withValues(alpha: 0.3)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  incompleto ? LucideIcons.circleAlert : LucideIcons.clock,
                  color: color,
                  size: AppTheme.icon20,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppTheme.captionStrong.copyWith(color: color),
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      Text(
                        message,
                        textAlign: TextAlign.justify,
                        style: AppTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (incompleto)
                  Icon(
                    LucideIcons.chevronRight,
                    color: color,
                    size: AppTheme.icon18,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _ratingBadge() {
    final promedio = _promedio;
    if (promedio == null) return null;
    if (promedio.total == 0) {
      return Text(
        'Sin calificar',
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 12),
          color: AppTheme.textTertiary,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          LucideIcons.star,
          size: AppTheme.icon15,
          color: AppTheme.ratingStar,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing3)),
        Text(
          promedio.promedio.toStringAsFixed(1),
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 12),
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing3)),
        Text(
          '(${promedio.total})',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 12),
            color: AppTheme.textTertiary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _proveedor;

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
                    // ── Header horizontal (con retroceso a la izquierda) ────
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
                            initials: _initials,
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
                                if (p?.razonSocial != null &&
                                    p!.razonSocial!.isNotEmpty)
                                  Text(
                                    p.razonSocial!,
                                    style: AppTheme.titleSmall,
                                  ),
                                if (p?.nombreComercial != null &&
                                    p!.nombreComercial!.isNotEmpty) ...[
                                  SizedBox(
                                    height: AppTheme.scale(
                                      context,
                                      AppTheme.spacing2,
                                    ),
                                  ),
                                  Text(
                                    p.nombreComercial!,
                                    style: AppTheme.bodySmall,
                                  ),
                                ],
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                                Row(
                                  children: [
                                    _estadoBadge(
                                      p?.estado ??
                                          EstadoProveedorEnum.pendiente,
                                    ),
                                    if (_ratingBadge() != null) ...[
                                      SizedBox(
                                        width: AppTheme.scale(
                                          context,
                                          AppTheme.spacing10,
                                        ),
                                      ),
                                      Text(
                                        '·',
                                        style: TextStyle(
                                          color: AppTheme.textTertiary,
                                        ),
                                      ),
                                      SizedBox(
                                        width: AppTheme.scale(
                                          context,
                                          AppTheme.spacing10,
                                        ),
                                      ),
                                      // Flexible + ellipsis: sin esto, un
                                      // nombre de negocio largo empuja
                                      // "Sin calificar" fuera del ancho
                                      // disponible y rompe el layout.
                                      Flexible(child: _ratingBadge()!),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (p != null &&
                        p.estado != EstadoProveedorEnum.activo &&
                        p.estado != EstadoProveedorEnum.inactivo) ...[
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      _buildNivelBanner(p),
                    ],

                    if (_cumplimiento != null) ...[
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      _buildCumplimientoCard(_cumplimiento!),
                    ],

                    // ── Opciones ────────────────────────────────────────────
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
                            const _ActivoParaRecibirPedidosTile(),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.pencil,
                              label: 'Editar perfil',
                              onTap: () async {
                                final isJuridica = p?.tipoPersona == 'J';
                                final route = isJuridica
                                    ? AppRoutes.editProfileJuridico
                                    : AppRoutes.editProfileNatural;

                                await Navigator.pushNamed(context, route);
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
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.mapPin,
                              label: 'Mis Direcciones',
                              onTap: () {
                                final localId = p?.primerLocalId;
                                if (localId == null) {
                                  AppDialog.blocked(
                                    context,
                                    title: 'Datos incompletos',
                                    message:
                                        'No se encontró el local del negocio para cargar sus direcciones.',
                                  );
                                  return;
                                }
                                Navigator.pushNamed(
                                  context,
                                  AppRoutes.providerAddresses,
                                  arguments: localId,
                                );
                              },
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.landmark,
                              label: 'Cuentas bancarias',
                              onTap: () => Navigator.pushNamed(
                                context,
                                AppRoutes.userBankAccounts,
                              ),
                            ),
                            if (!isIOSApp) ...[
                              _divider(),
                              IconActionTile(
                                icon: LucideIcons.crown,
                                label: 'Suscripciones',
                                onTap: () => Navigator.pushNamed(
                                  context,
                                  AppRoutes.subscription,
                                ),
                              ),
                            ],
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.layoutGrid,
                              label: 'Mi Negocio',
                              onTap: () {
                                final proveedorId = p?.id;
                                if (proveedorId == null) {
                                  AppDialog.blocked(
                                    context,
                                    title: 'Error de identificación',
                                    message:
                                        'No se pudo identificar el negocio para cargar las categorías.',
                                  );
                                  return;
                                }
                                Navigator.pushNamed(
                                  context,
                                  AppRoutes.providerCategories,
                                  arguments: proveedorId,
                                );
                              },
                            ),
                            _divider(),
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
                                      const AccountManagementScreen.proveedor(),
                                ),
                              ),
                            ),
                            _divider(),
                            IconActionTile(
                              icon: LucideIcons.logOut,
                              label: 'Cerrar sesión',
                              color: AppTheme.errorColor,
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

/// Toggle "Activo para recibir pedidos": puramente visual -- no hay forma
/// de confirmar desde el frontend que el backend respete o exponga este
/// estado, así que se muestra deshabilitado en vez de fingir que se puede
/// cambiar.
class _ActivoParaRecibirPedidosTile extends StatelessWidget {
  const _ActivoParaRecibirPedidosTile();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
        vertical: AppTheme.scale(context, AppTheme.spacing10),
      ),
      child: Row(
        children: [
          IconBadge(
            icon: LucideIcons.store,
            color: AppTheme.primaryColor,
            size: AppTheme.icon36,
            iconSize: AppTheme.icon19,
            borderRadius: AppTheme.radius8,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing14)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Activo para recibir pedidos',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 15),
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  'Próximamente',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    color: AppTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const Switch(
            value: true,
            activeThumbColor: AppTheme.secondaryColor,
            onChanged: null,
          ),
        ],
      ),
    );
  }
}
