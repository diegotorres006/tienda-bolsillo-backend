import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/proveedor_direccion_model.dart';
import 'package:tienda_bolsillo/service/provider_address_service.dart';
import 'package:tienda_bolsillo/widgets/proveedor_direcciones/direccion_form_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:tienda_bolsillo/widgets/circle_icon_badge.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ProveedorDireccionesScreen extends StatefulWidget {
  final int localProveedorId;

  const ProveedorDireccionesScreen({super.key, required this.localProveedorId});

  @override
  State<ProveedorDireccionesScreen> createState() =>
      _ProveedorDireccionesScreenState();
}

class _ProveedorDireccionesScreenState
    extends State<ProveedorDireccionesScreen> {
  final _service = ProviderAddressService();
  List<ProveedorDireccionModel> _addresses = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await _service.listAddresses(widget.localProveedorId);
      if (!mounted) return;
      setState(() {
        _addresses = result;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AppErrorMessages.fromException(e);
        _isLoading = false;
      });
    }
  }

  Future<void> _openAdd() async {
    final saved = await DireccionFormSheet.show(
      context,
      localProveedorId: widget.localProveedorId,
    );
    if (saved) _loadAddresses();
  }

  Future<void> _openEdit(ProveedorDireccionModel address) async {
    final saved = await DireccionFormSheet.show(
      context,
      localProveedorId: widget.localProveedorId,
      editing: address,
    );
    if (saved) _loadAddresses();
  }

  Future<void> _confirmDelete(ProveedorDireccionModel address) async {
    final confirm = await AppDialog.confirm(
      context,
      title: 'Eliminar dirección',
      message:
          '¿Estás seguro de eliminar la dirección "${address.descripcionCorta}"?',
      confirmLabel: 'Eliminar',
    );
    if (confirm != true || !mounted) return;
    try {
      await _service.deleteAddress(address.id);
      if (!mounted) return;
      _loadAddresses();
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error al eliminar',
        message: 'No se pudo eliminar la dirección: $e',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: const SimpleAppBar(
        title: 'Mis Direcciones',
        showBottomDivider: true,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAdd,
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: AppTheme.white,
        child: const Icon(LucideIcons.plus),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryColor),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon48,
              color: AppTheme.errorColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.overlayStrong),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            TextButton.icon(
              onPressed: _loadAddresses,
              icon: const Icon(LucideIcons.refreshCw),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (_addresses.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              LucideIcons.mapPinOff,
              size: AppTheme.icon56,
              color: AppTheme.border,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            Text(
              'No tienes direcciones registradas',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 15),
                color: AppTheme.textSecondary,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              'Toca + para agregar una',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 13),
                color: AppTheme.textTertiary,
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadAddresses,
      color: AppTheme.primaryColor,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, 100),
        ),
        itemCount: _addresses.length,
        separatorBuilder: (_, _) =>
            Divider(height: 1, color: AppTheme.surfaceSubtle),
        itemBuilder: (_, index) => _DireccionCard(
          address: _addresses[index],
          onEdit: () => _openEdit(_addresses[index]),
          onDelete: () => _confirmDelete(_addresses[index]),
        ),
      ),
    );
  }
}

// ── Card ─────────────────────────────────────────────────────────────────────

enum _CardAction { edit, delete }

class _DireccionCard extends StatelessWidget {
  final ProveedorDireccionModel address;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _DireccionCard({
    required this.address,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing14),
          horizontal: AppTheme.scale(context, AppTheme.spacing4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _labelTipo(address.tipoDireccion),
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                if (address.esPrincipal)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppTheme.scale(context, AppTheme.spacing7),
                      vertical: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.successColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppTheme.radius4),
                    ),
                    child: Text(
                      'PRINCIPAL',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 12),
                        fontWeight: FontWeight.w700,
                        color: AppTheme.successColor,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                PopupMenuButton<_CardAction>(
                  icon: CircleIconBadge(
                    child: Icon(
                      LucideIcons.moreVertical,
                      size: AppTheme.icon20,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  padding: EdgeInsets.zero,
                  onSelected: (action) {
                    if (action == _CardAction.edit) onEdit();
                    if (action == _CardAction.delete) onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _CardAction.edit,
                      child: Text('Editar'),
                    ),
                    PopupMenuItem(
                      value: _CardAction.delete,
                      child: Text(
                        'Eliminar',
                        style: TextStyle(color: AppTheme.errorColor),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

            if (address.avenidaPrincipal != null &&
                address.avenidaPrincipal!.isNotEmpty) ...[
              Text(
                address.avenidaSecundaria != null &&
                        address.avenidaSecundaria!.isNotEmpty
                    ? '${address.avenidaPrincipal} y ${address.avenidaSecundaria}'
                    : address.avenidaPrincipal!,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 15),
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
              if (address.numeroCasa != null && address.numeroCasa!.isNotEmpty)
                Text('N° ${address.numeroCasa}', style: AppTheme.bodySmall),
            ],

            if (address.cantonNombre.isNotEmpty) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing3)),
              Text(
                address.parroquiaNombre.isNotEmpty
                    ? '${address.parroquiaNombre}, ${address.cantonNombre}'
                    : address.cantonNombre,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 13),
                  color: AppTheme.textSecondary,
                ),
              ),
            ],

            if (address.referencia.isNotEmpty) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing3)),
              Text(
                address.referencia,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 13),
                  color: AppTheme.textSecondary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],

            if (address.tieneGps) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
              Row(
                children: [
                  Icon(
                    LucideIcons.crosshair,
                    size: AppTheme.icon12,
                    color: AppTheme.textTertiary,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                  Text(
                    '${address.latitud.toStringAsFixed(5)}, ${address.longitud.toStringAsFixed(5)}',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      color: AppTheme.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _labelTipo(String tipo) {
    switch (tipo) {
      case 'LOCAL_PRINCIPAL':
        return 'LOCAL PRINCIPAL';
      case 'LOCAL_SUCURSAL':
        return 'LOCAL SUCURSAL';
      case 'DOMICILIO_SRI':
        return 'DOMICILIO SRI';
      case 'ENTREGA':
        return 'DIRECCIÓN DE ENTREGA';
      default:
        return tipo;
    }
  }
}
