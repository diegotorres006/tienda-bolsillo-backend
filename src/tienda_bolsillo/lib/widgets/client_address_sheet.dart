import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';
import 'package:tienda_bolsillo/service/client_address_service.dart';
import 'package:tienda_bolsillo/utils/referencia_entrega.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/location_picker/location_picker_screen.dart';
import 'package:tienda_bolsillo/widgets/location_picker/location_preview_map.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Bottom sheet reutilizable para gestionar y seleccionar direcciones del cliente.
///
/// Uso:
/// ```dart
/// final result = await ClientAddressSheet.show(context, initialSelected: current);
/// if (result != null) { /* result == null -> "sin dirección" */ }
/// ```
class ClientAddressSheet extends StatefulWidget {
  final ClienteDireccionModel? initialSelected;
  final bool formMode;
  final ClienteDireccionModel? editTarget;

  const ClientAddressSheet({
    super.key,
    this.initialSelected,
    this.formMode = false,
    this.editTarget,
  });

  /// Muestra el bottom sheet y retorna la dirección seleccionada,
  /// o `null` si el usuario eligió "Sin dirección" o cerró sin cambios.
  static Future<ClienteDireccionModel?> show(
    BuildContext context, {
    ClienteDireccionModel? initialSelected,
  }) {
    return showModalBottomSheet<ClienteDireccionModel?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: true,
      enableDrag: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (_) => ClientAddressSheet(initialSelected: initialSelected),
    );
  }

  /// Abre el formulario directamente (sin panel de lista) para crear o editar
  /// una dirección. No retorna ninguna selección — usar para gestión de direcciones.
  static Future<void> showForm(
    BuildContext context, {
    ClienteDireccionModel? editing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: true,
      enableDrag: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (_) => ClientAddressSheet(formMode: true, editTarget: editing),
    );
  }

  @override
  State<ClientAddressSheet> createState() => _ClientAddressSheetState();
}

class _ClientAddressSheetState extends State<ClientAddressSheet> {
  final _service = ClientAddressService();
  final _sheetController = DraggableScrollableController();

  // Panel: 0 = lista, 1 = formulario
  int _panel = 0;

  List<ClienteDireccionModel> _addresses = [];
  bool _isLoading = true;
  String? _loadError;

  ClienteDireccionModel? _selected;
  int? _deletingAddressId;

  // Formulario
  final _formKey = GlobalKey<FormState>();
  ClienteDireccionModel? _editTarget; // null = crear nuevo
  bool _isSaving = false;
  String? _saveError;

  // La coordenada determina el territorio; el backend lo deriva por reverse
  // geocoding, sin pedir provincia/cantón/parroquia por separado.
  double? _lat;
  double? _lng;

  late final TextEditingController _callePrincipalCtrl;
  late final TextEditingController _calleSecundariaCtrl;
  late final TextEditingController _numeroCasaCtrl;
  late final TextEditingController _referenciaCtrl;
  bool _esPrincipal = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialSelected;
    _callePrincipalCtrl = TextEditingController();
    _calleSecundariaCtrl = TextEditingController();
    _numeroCasaCtrl = TextEditingController();
    _referenciaCtrl = TextEditingController();
    _loadData();
    if (widget.formMode) {
      _panel = 1;
      if (widget.editTarget != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openForm(edit: widget.editTarget);
        });
      }
    }
  }

  @override
  void dispose() {
    _sheetController.dispose();
    _callePrincipalCtrl.dispose();
    _calleSecundariaCtrl.dispose();
    _numeroCasaCtrl.dispose();
    _referenciaCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final addresses = await _service.listAddresses();
      if (!mounted) return;
      setState(() {
        _addresses = addresses;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _isLoading = false;
      });
    }
  }

  void _openForm({ClienteDireccionModel? edit}) {
    _editTarget = edit;
    _saveError = null;

    if (edit != null) {
      _callePrincipalCtrl.text = edit.callePrincipal ?? '';
      _calleSecundariaCtrl.text = edit.calleSecundaria ?? '';
      _numeroCasaCtrl.text = edit.numeroCasa ?? '';
      _referenciaCtrl.text = edit.referencia;
      _esPrincipal = edit.esPrincipal;
      _lat = edit.latitud;
      _lng = edit.longitud;
    } else {
      _callePrincipalCtrl.clear();
      _calleSecundariaCtrl.clear();
      _numeroCasaCtrl.clear();
      _referenciaCtrl.clear();
      _esPrincipal = false;
      _lat = null;
      _lng = null;
    }

    setState(() => _panel = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sheetController.isAttached) {
        _sheetController.animateTo(
          0.92,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  static String? _opcional(String value) {
    final limpio = value.trim();
    return limpio.isEmpty ? null : limpio;
  }

  Future<void> _abrirMapa() async {
    final result = await LocationPickerScreen.show(
      context,
      initialLat: _lat,
      initialLng: _lng,
    );
    if (result != null && mounted) {
      setState(() {
        _lat = result.lat;
        _lng = result.lng;
      });
    }
  }

  Future<void> _saveForm() async {
    if (_lat == null || _lng == null) {
      setState(() => _saveError = 'Marca la ubicación en el mapa');
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      ClienteDireccionModel saved;
      if (_editTarget == null) {
        saved = await _service.createAddress(
          latitud: _lat!,
          longitud: _lng!,
          callePrincipal: _opcional(_callePrincipalCtrl.text),
          calleSecundaria: _opcional(_calleSecundariaCtrl.text),
          numeroCasa: _opcional(_numeroCasaCtrl.text),
          referencia: _referenciaCtrl.text.trim(),
          esPrincipal: _esPrincipal,
        );
      } else {
        saved = await _service.updateAddress(
          _editTarget!.id,
          latitud: _lat,
          longitud: _lng,
          callePrincipal: _callePrincipalCtrl.text.trim(),
          calleSecundaria: _calleSecundariaCtrl.text.trim(),
          numeroCasa: _numeroCasaCtrl.text.trim(),
          referencia: _referenciaCtrl.text.trim(),
          esPrincipal: _esPrincipal,
        );
      }
      if (!mounted) return;
      if (widget.formMode) {
        Navigator.of(context).pop();
        return;
      }
      final updated = await _service.listAddresses();
      if (!mounted) return;
      setState(() {
        _addresses = updated;
        _selected = saved;
        _isSaving = false;
        _panel = 0;
      });
      if (_sheetController.isAttached) {
        _sheetController.animateTo(
          0.55,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeIn,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = e.toString();
        _isSaving = false;
      });
    }
  }

  Future<void> _deleteAddress(ClienteDireccionModel addr) async {
    if (_deletingAddressId == addr.id) return;
    final confirm = await AppDialog.warn(
      context,
      title: 'Eliminar dirección',
      message: '¿Estás seguro de eliminar "${addr.descripcionCorta}"?',
      confirmLabel: 'Eliminar',
    );
    if (confirm != true || !mounted) return;
    setState(() => _deletingAddressId = addr.id);
    try {
      await _service.deleteAddress(addr.id);
      if (!mounted) return;
      final updated = await _service.listAddresses();
      if (!mounted) return;
      setState(() {
        _addresses = updated;
        if (_selected?.id == addr.id) _selected = null;
      });
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error',
        message: AppErrorMessages.fromException(e),
      );
    } finally {
      if (mounted && _deletingAddressId == addr.id) {
        setState(() => _deletingAddressId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final initSize = widget.formMode ? 0.92 : 0.55;
    return DraggableScrollableSheet(
      controller: _sheetController,
      initialChildSize: initSize,
      minChildSize: widget.formMode ? 0.6 : 0.4,
      maxChildSize: 0.95,
      expand: false,
      snap: true,
      snapSizes: widget.formMode ? const [0.92, 0.95] : const [0.55, 0.95],
      builder: (context, scrollController) {
        return Column(
          children: [
            _buildHandle(),
            _buildHeader(),
            const Divider(height: 1),
            Expanded(
              child: _panel == 0
                  ? _buildListPanel(controller: scrollController)
                  : _buildFormPanel(scrollController: scrollController),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHandle() => const SheetDragHandle();

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing4),
        AppTheme.scale(context, AppTheme.spacing8),
        AppTheme.scale(context, AppTheme.spacing8),
      ),
      child: SizedBox(
        height: AppTheme.scale(context, 40),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, 44),
              ),
              child: Text(
                _panel == 0
                    ? 'Dirección de entrega'
                    : (_editTarget == null
                          ? 'Nueva dirección'
                          : 'Editar dirección'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 16),
                  fontWeight: FontWeight.w700,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_panel == 1)
              Positioned(
                left: 0,
                child: IconButton(
                  icon: const Icon(
                    LucideIcons.chevronLeft,
                    size: AppTheme.icon20,
                  ),
                  onPressed: widget.formMode
                      ? () => Navigator.of(context).pop()
                      : () {
                          setState(() => _panel = 0);
                          if (_sheetController.isAttached) {
                            _sheetController.animateTo(
                              0.55,
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeIn,
                            );
                          }
                        },
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                ),
              ),
            Positioned(
              right: 0,
              child: IconButton(
                icon: const Icon(LucideIcons.x, size: AppTheme.icon20),
                onPressed: () => Navigator.of(context).pop(_selected),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListPanel({ScrollController? controller}) {
    if (_isLoading) {
      return Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, 32)),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          children: [
            Text(
              _loadError!,
              style: const TextStyle(color: AppTheme.errorColor),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            TextButton.icon(
              onPressed: _loadData,
              icon: const Icon(LucideIcons.refreshCw),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ListView(
            controller: controller,
            shrinkWrap: true,
            padding: EdgeInsets.symmetric(
              vertical: AppTheme.scale(context, AppTheme.spacing8),
            ),
            children: [
              if (_addresses.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing16),
                    vertical: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: Text(
                    'No tienes direcciones guardadas',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: AppTheme.scaleText(context, 13),
                    ),
                  ),
                )
              else
                ..._addresses.map(
                  (addr) => _AddressTile(
                    title: addr.descripcionCorta,
                    subtitle: addr.referencia,
                    icon: addr.esPrincipal
                        ? LucideIcons.house
                        : LucideIcons.mapPin,
                    badge: addr.esPrincipal ? 'Principal' : null,
                    isSelected: _selected?.id == addr.id,
                    onTap: () => setState(() => _selected = addr),
                    onEdit: addr.isLocked || _deletingAddressId == addr.id
                        ? null
                        : () => _openForm(edit: addr),
                    onDelete: addr.isLocked || _deletingAddressId == addr.id
                        ? null
                        : () => _deleteAddress(addr),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing8),
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing16),
          ),
          child: Column(
            children: [
              OutlinedButton.icon(
                onPressed: () => _openForm(),
                icon: const Icon(LucideIcons.plus, size: AppTheme.icon18),
                label: const Text('Agregar nueva dirección'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primaryColor,
                  side: const BorderSide(color: AppTheme.primaryColor),
                  minimumSize: const Size(double.infinity, 46),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              CustomButton(
                text: 'Confirmar',
                onPressed: () => Navigator.of(context).pop(_selected),
                customColor: AppTheme.primaryColor,
                height: AppTheme.scale(context, 50),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFormPanel({ScrollController? scrollController}) {
    return SingleChildScrollView(
      controller: scrollController,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, 32),
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildGeoSection(),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),

            AppFormField(
              controller: _callePrincipalCtrl,
              label: 'Calle principal',
              hintText: 'Calle, avenida o sector ',
              isRequired: true,
              maxLength: 150,
              textCapitalization: TextCapitalization.words,
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return 'Campo obligatorio';
                if (t.length < 2) return 'Mínimo 2 caracteres';
                if (t.length > 150) return 'Máximo 150 caracteres';
                return null;
              },
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            AppFormField(
              controller: _calleSecundariaCtrl,
              label: 'Calle secundaria / intersección',
              hintText: 'Calle, avenida o sector secundaria',
              isRequired: true,
              maxLength: 150,
              textCapitalization: TextCapitalization.words,
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return 'Campo obligatorio';
                if (t.length < 2) return 'Mínimo 2 caracteres';
                if (t.length > 150) return 'Máximo 150 caracteres';
                return null;
              },
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            AppFormField(
              controller: _numeroCasaCtrl,
              label: 'Número de casa ',
              hintText: 'Ingresa el número de tu casa',
              isRequired: true,
              maxLength: 20,
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return 'Campo obligatorio';
                if (t.length > 20) return 'Máximo 20 caracteres';
                return null;
              },
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            AppFormField(
              controller: _referenciaCtrl,
              label: 'Referencia',
              hintText:
                  'Describe con detalle el lugar donde quieres recibir tu pedido.',
              isRequired: true,
              minLines: 2,
              maxLines: 3,
              maxLength: maxLongitudReferencia,
              showCounter: true,
              textCapitalization: TextCapitalization.sentences,
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return 'Campo obligatorio';
                return validarReferenciaEntrega(t);
              },
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),

            SwitchListTile(
              title: Text(
                'Marcar como dirección principal',
                style: TextStyle(fontSize: AppTheme.scaleText(context, 14)),
              ),
              value: _esPrincipal,
              onChanged: (v) => setState(() => _esPrincipal = v),
              activeThumbColor: AppTheme.primaryColor,
              contentPadding: EdgeInsets.zero,
            ),

            if (_saveError != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing10),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.errorColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppTheme.radius10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Text(
                  _saveError!,
                  style: TextStyle(
                    color: AppTheme.errorColor,
                    fontSize: AppTheme.scaleText(context, 13),
                  ),
                ),
              ),
            ],
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            CustomButton(
              text: _isSaving
                  ? 'Guardando...'
                  : (_editTarget == null ? 'Guardar dirección' : 'Actualizar'),
              isLoading: _isSaving,
              isDisabled: _isSaving,
              onPressed: _saveForm,
              customColor: AppTheme.primaryColor,
              height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGeoSection() {
    final tieneUbicacion = _lat != null && _lng != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tieneUbicacion) ...[
          LocationPreviewMap(lat: _lat!, lng: _lng!),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _abrirMapa,
              icon: const Icon(LucideIcons.pencil, size: AppTheme.icon16),
              label: const Text('Cambiar ubicación'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primaryColor,
              ),
            ),
          ),
        ] else
          CustomButton(
            text: 'Marcar en el mapa',
            onPressed: _abrirMapa,
            customColor: AppTheme.primaryColor,
            height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
          ),
      ],
    );
  }
}

class _AddressTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final String? badge;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _AddressTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.badge,
    required this.isSelected,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing16),
          vertical: AppTheme.scale(context, AppTheme.spacing10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: AppTheme.scale(context, 38),
              height: AppTheme.scale(context, 38),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected
                    ? AppTheme.primaryColor.withValues(alpha: 0.10)
                    : AppTheme.surfaceSubtle,
              ),
              child: Icon(
                icon,
                size: AppTheme.icon18,
                color: isSelected
                    ? AppTheme.primaryColor
                    : AppTheme.textSecondary,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 14),
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? AppTheme.primaryColor
                                : AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing6),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: AppTheme.scale(
                              context,
                              AppTheme.spacing6,
                            ),
                            vertical: AppTheme.scale(
                              context,
                              AppTheme.spacing2,
                            ),
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor.withValues(
                              alpha: 0.10,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppTheme.radius5,
                            ),
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                  Text(
                    subtitle,
                    style: AppTheme.caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (isSelected)
              Padding(
                padding: EdgeInsets.only(
                  left: AppTheme.scale(context, AppTheme.spacing8),
                  top: AppTheme.scale(context, AppTheme.spacing2),
                ),
                child: Icon(
                  LucideIcons.checkCircle,
                  color: AppTheme.primaryColor,
                  size: AppTheme.icon20,
                ),
              )
            else if (onEdit != null || onDelete != null) ...[
              if (onEdit != null)
                _iconBtn(
                  context,
                  LucideIcons.pencil,
                  AppTheme.textSecondary,
                  onEdit!,
                ),
              if (onDelete != null)
                _iconBtn(
                  context,
                  LucideIcons.trash2,
                  AppTheme.errorColor,
                  onDelete!,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _iconBtn(
    BuildContext context,
    IconData icon,
    Color color,
    VoidCallback onPressed,
  ) {
    final size = AppTheme.scale(context, 34);
    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        icon: Icon(icon, size: AppTheme.icon18, color: color),
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints(minWidth: size, minHeight: size),
      ),
    );
  }
}
