import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/provider_categories_controller.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/proveedor_model.dart';
import 'package:tienda_bolsillo/screens/gestion_sucursales_screen.dart';
import 'package:tienda_bolsillo/screens/traslados_pendientes_screen.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/widgets/app_card.dart';
import 'package:tienda_bolsillo/widgets/icon_action_tile.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

// El MVP no incluye gestión de sucursales ni invitar operarios a un local
// (la necesidad de varios operarios en una misma cuenta ya está cubierta de
// otra forma) -- se oculta hasta validar la hipótesis del negocio, sin
// borrar el flujo (GestionSucursalesScreen, GestionMiembroLocalScreen) para
// reactivarlo más adelante.
const bool _gestionSucursalesHabilitada = false;

class ProviderBusinessCategoriesScreen extends StatefulWidget {
  final int providerId;

  const ProviderBusinessCategoriesScreen({super.key, required this.providerId});

  @override
  State<ProviderBusinessCategoriesScreen> createState() =>
      _ProviderBusinessCategoriesScreenState();
}

class _ProviderBusinessCategoriesScreenState
    extends State<ProviderBusinessCategoriesScreen> {
  late final ProviderCategoriesController _controller;
  final _proveedorService = ProveedorService();
  bool _esMiembroDelegado = false;
  ProveedorResponse? _proveedor;
  Uint8List? _avatarBytes;

  @override
  void initState() {
    super.initState();
    _controller = ProviderCategoriesController(providerId: widget.providerId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.loadCurrentCategories();
    });
    _loadProveedor();
  }

  Future<void> _loadProveedor() async {
    try {
      final proveedor = await _proveedorService.getAuthenticatedProvider();
      if (!mounted) return;
      setState(() {
        _esMiembroDelegado = proveedor.esMiembroDelegado;
        _proveedor = proveedor;
      });
      if (proveedor.fotoPerfilId != null) {
        final bytes = await _proveedorService.getImageBytes(
          proveedor.fotoPerfilId!,
        );
        if (mounted && bytes != null) {
          setState(() => _avatarBytes = bytes);
        }
      }
    } catch (_) {}
  }

  String get _iniciales {
    final src = _proveedor?.razonSocial ?? _proveedor?.nombreComercial ?? 'PR';
    final words = src.trim().split(RegExp(r'\s+'));
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    }
    return src.isNotEmpty ? src[0].toUpperCase() : 'P';
  }

  @override
  void dispose() {
    _controller.dispose();
    _proveedorService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _controller,
      child: Consumer<ProviderCategoriesController>(
        builder: (context, ctrl, _) {
          return Scaffold(
            backgroundColor: AppTheme.surfaceSubtle,
            appBar: AppBar(
              title: const Text('Mi Negocio'),
              leading: IconButton(
                icon: const Icon(LucideIcons.chevronLeft),
                tooltip: 'Volver',
                onPressed: () => Navigator.pop(context),
              ),
            ),
            body: Column(
              children: [
                if (_proveedor != null) ...[
                  _buildNegocioHeader(_proveedor!, ctrl),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                ],
                // Traslados pendientes es el flujo de mover stock entre
                // sucursales -- sin gestión de sucursales no hay entre qué
                // trasladar, así que va detrás del mismo flag.
                if (_gestionSucursalesHabilitada) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.scale(context, AppTheme.spacing16),
                      AppTheme.scale(context, AppTheme.spacing12),
                      AppTheme.scale(context, AppTheme.spacing16),
                      0,
                    ),
                    child: AppCard(
                      child: Column(
                        children: [
                          if (!_esMiembroDelegado)
                            IconActionTile(
                              icon: LucideIcons.users,
                              label: 'Gestión de sucursales',
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const GestionSucursalesScreen(),
                                ),
                              ),
                            ),
                          if (!_esMiembroDelegado)
                            const Divider(
                              height: 1,
                              color: AppTheme.border,
                              indent: 16,
                              endIndent: 16,
                            ),
                          IconActionTile(
                            icon: LucideIcons.arrowRightLeft,
                            label: 'Traslados pendientes',
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const TrasladosPendientesScreen(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                ],
                if (ctrl.errorMessage != null)
                  Expanded(
                    child: _ErrorView(
                      message: ctrl.errorMessage!,
                      onRetry: ctrl.loadCurrentCategories,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Ficha de identidad del negocio: nombre, estado, documento, antigüedad
  /// y categorías, todo junto en una sola tarjeta -- antes esta pantalla
  /// arrancaba directo en una lista de categorías sin decir de qué negocio
  /// se trataba.
  Widget _buildNegocioHeader(
    ProveedorResponse p,
    ProviderCategoriesController ctrl,
  ) {
    final nombre = p.nombreComercial ?? p.razonSocial ?? p.nombreCompleto;
    final documentoLabel = p.ruc != null ? 'RUC' : 'Cédula';
    final documento = p.ruc ?? p.cedula;
    // No se usa fechaInicioActividadComercial acá: es la fecha de inicio de
    // actividad comercial del negocio (para RUC/impuestos), no cuándo se
    // unió a Tienda Bolsillo -- y puede venir vacía o con una fecha por
    // defecto del selector, no una fecha real. createdAt es la única que
    // siempre refleja "miembro desde" con precisión.
    final desde = p.createdAt;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        0,
      ),
      child: AppCard(
        child: Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UserAvatar(
                    initials: _iniciales,
                    imageBytes: _avatarBytes,
                    radius: AppTheme.scale(context, 32),
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing14)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nombre,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 18),
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing6),
                        ),
                        _estadoBadge(p.estado),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
              const Divider(height: 1, color: AppTheme.border),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              if (documento != null)
                _infoRow(
                  icon: LucideIcons.idCard,
                  label: documentoLabel,
                  value: documento,
                ),
              _infoRow(
                icon: LucideIcons.calendar,
                label: 'Miembro desde',
                value: DateFormat('MMMM yyyy', 'es').format(desde),
              ),
              _buildCategoriasRow(ctrl),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppTheme.icon16, color: AppTheme.textSecondary),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Text(
            '$label: ',
            style: AppTheme.caption.copyWith(fontWeight: FontWeight.w600),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTheme.caption.copyWith(color: AppTheme.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoriasRow(ProviderCategoriesController ctrl) {
    final Widget contenido;
    if (ctrl.errorMessage != null) {
      contenido = Text(
        'No se pudieron cargar tus categorías',
        style: AppTheme.caption,
      );
    } else if (ctrl.isLoading) {
      contenido = Text('Cargando...', style: AppTheme.caption);
    } else if (ctrl.currentCategorias.isEmpty) {
      contenido = Text('Sin categorías registradas', style: AppTheme.caption);
    } else {
      contenido = Wrap(
        spacing: AppTheme.scale(context, AppTheme.spacing6),
        runSpacing: AppTheme.scale(context, AppTheme.spacing6),
        children: ctrl.currentCategorias
            .map((c) => _CategoriaChip(nombre: c.nombre))
            .toList(),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          LucideIcons.layoutGrid,
          size: AppTheme.icon16,
          color: AppTheme.textSecondary,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Expanded(child: contenido),
      ],
    );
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
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing8),
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Row(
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
      ),
    );
  }
}

class _CategoriaChip extends StatelessWidget {
  final String nombre;

  const _CategoriaChip({required this.nombre});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing10),
        vertical: AppTheme.scale(context, AppTheme.spacing4),
      ),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Text(
        nombre,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w600,
          color: AppTheme.primaryColor,
        ),
      ),
    );
  }
}

// ── Vista de error ────────────────────────────────────────────────────────────

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.triangleAlert,
              color: AppTheme.errorColor,
              size: AppTheme.icon32,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.errorColor),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}
