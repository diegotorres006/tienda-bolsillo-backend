import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';
import 'package:tienda_bolsillo/service/client_address_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/client_address_sheet.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class MisDireccionesScreen extends StatefulWidget {
  const MisDireccionesScreen({super.key});

  @override
  State<MisDireccionesScreen> createState() => _MisDireccionesScreenState();
}

class _MisDireccionesScreenState extends State<MisDireccionesScreen> {
  final _service = ClientAddressService();
  List<ClienteDireccionModel> _addresses = [];
  bool _isLoading = true;
  String? _error;
  int? _deletingAddressId;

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
      final result = await _service.listAddresses();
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
    await ClientAddressSheet.showForm(context);
    _loadAddresses();
  }

  Future<void> _openEdit(ClienteDireccionModel address) async {
    await ClientAddressSheet.showForm(context, editing: address);
    _loadAddresses();
  }

  // La única vía para eliminar una dirección guardada era pasar por el
  // selector de checkout (ClientAddressSheet.show, con su panel de lista) —
  // "Mis direcciones" solo ofrecía agregar/editar. Se agrega acá la misma
  // acción de borrado que ya existe en ese selector y en el equivalente del
  // proveedor (ProveedorDireccionesScreen), para no depender de un flujo no
  // relacionado para gestionar las direcciones propias.
  Future<void> _confirmDelete(ClienteDireccionModel address) async {
    if (_deletingAddressId == address.id) return;
    final confirm = await AppDialog.warn(
      context,
      title: 'Eliminar dirección',
      message: '¿Estás seguro de eliminar "${address.descripcionCorta}"?',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
      icon: LucideIcons.trash2,
      iconColor: AppTheme.errorColor,
      confirmColor: AppTheme.errorColor,
    );
    if (!confirm || !mounted) return;
    setState(() => _deletingAddressId = address.id);
    try {
      await _service.deleteAddress(address.id);
      if (!mounted) return;
      await _loadAddresses();
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error al eliminar',
        message: AppErrorMessages.fromException(e),
      );
    } finally {
      if (mounted) setState(() => _deletingAddressId = null);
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
              LucideIcons.house,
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
        itemBuilder: (_, index) => _AddressCard(
          address: _addresses[index],
          onTap: _addresses[index].isLocked
              ? null
              : () => _openEdit(_addresses[index]),
          onDelete: _addresses[index].isLocked
              ? null
              : () => _confirmDelete(_addresses[index]),
          isDeleting: _deletingAddressId == _addresses[index].id,
        ),
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  final ClienteDireccionModel address;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final bool isDeleting;

  const _AddressCard({
    required this.address,
    this.onTap,
    this.onDelete,
    this.isDeleting = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing4),
          vertical: AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _buildContent(context)),
            if (onDelete != null || isDeleting) ...[
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
              isDeleting
                  ? Padding(
                      padding: EdgeInsets.all(
                        AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      child: SizedBox(
                        width: AppTheme.scale(context, 18),
                        height: AppTheme.scale(context, 18),
                        child: const CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(
                        LucideIcons.trash2,
                        size: AppTheme.icon18,
                      ),
                      color: AppTheme.errorColor,
                      onPressed: onDelete,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                    ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (address.esPrincipal || address.isLocked) ...[
          Row(
            children: [
              if (address.esPrincipal) ...[
                Text(
                  'PRINCIPAL',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    fontWeight: FontWeight.w700,
                    color: AppTheme.successColor,
                    letterSpacing: 0.5,
                  ),
                ),
                if (address.isLocked)
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
              ],
              if (address.isLocked)
                Text(
                  'PEDIDO ACTIVO',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    fontWeight: FontWeight.w700,
                    color: AppTheme.warningColor,
                    letterSpacing: 0.5,
                  ),
                ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
        ],

        Text(
          address.descripcionCorta,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 15),
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        if ((address.numeroCasa ?? '').isNotEmpty) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          Text('N° ${address.numeroCasa}', style: AppTheme.bodySmall),
        ],
        if (!address.tieneUbicacion) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            'Sin ubicar en el mapa',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.warningColor),
          ),
        ],

        SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
        Text(
          address.parroquiaNombre.isNotEmpty
              ? '${address.parroquiaNombre}, ${address.cantonNombre}'
              : address.cantonNombre,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 13),
            color: AppTheme.textSecondary,
          ),
        ),

        if (address.referencia.isNotEmpty) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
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

        if (address.isLocked) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            'No se puede editar mientras esté vinculada a un pedido activo',
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              color: AppTheme.errorColor,
            ),
          ),
        ],
      ],
    );
  }
}
