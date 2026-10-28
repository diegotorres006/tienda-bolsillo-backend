import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/proveedor_direccion_model.dart';
import 'package:tienda_bolsillo/service/provider_address_service.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/location_picker/location_picker_screen.dart';
import 'package:tienda_bolsillo/widgets/location_picker/location_preview_map.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class DireccionFormSheet extends StatefulWidget {
  final int localProveedorId;
  final ProveedorDireccionModel? editing;

  const DireccionFormSheet({
    super.key,
    required this.localProveedorId,
    this.editing,
  });

  static Future<bool> show(
    BuildContext context, {
    required int localProveedorId,
    ProveedorDireccionModel? editing,
  }) async {
    final result = await showModalBottomSheet<bool>(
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
      builder: (_) => DireccionFormSheet(
        localProveedorId: localProveedorId,
        editing: editing,
      ),
    );
    return result ?? false;
  }

  @override
  State<DireccionFormSheet> createState() => _DireccionFormSheetState();
}

const _tiposDireccion = [
  ('LOCAL_PRINCIPAL', 'Local principal'),
  ('LOCAL_SUCURSAL', 'Local sucursal'),
  ('DOMICILIO_SRI', 'Domicilio SRI'),
  ('ENTREGA', 'Entrega'),
];

class _DireccionFormSheetState extends State<DireccionFormSheet> {
  final _service = ProviderAddressService();
  final _formKey = GlobalKey<FormState>();

  // Ubicación
  double? _latitud;
  double? _longitud;

  // Formulario
  String _tipoDireccion = 'LOCAL_PRINCIPAL';
  bool _esPrincipal = false;
  bool _isSaving = false;
  String? _saveError;

  final _avenidaPrincipalCtrl = TextEditingController();
  final _avenidaSecundariaCtrl = TextEditingController();
  final _numeroCasaCtrl = TextEditingController();
  final _referenciaCtrl = TextEditingController();
  final _detallesCtrl = TextEditingController();

  // Geo
  List<GeoItemModel> _provincias = [];
  List<GeoItemModel> _cantones = [];
  List<GeoItemModel> _parroquias = [];
  GeoItemModel? _selectedProvincia;
  GeoItemModel? _selectedCanton;
  GeoItemModel? _selectedParroquia;
  bool _loadingCantones = false;
  bool _loadingParroquias = false;
  bool _loadingProvincias = true;

  @override
  void initState() {
    super.initState();
    _loadProvincias();
    final edit = widget.editing;
    if (edit != null) {
      _tipoDireccion = edit.tipoDireccion.isNotEmpty
          ? edit.tipoDireccion
          : 'LOCAL_PRINCIPAL';
      _esPrincipal = edit.esPrincipal;
      _latitud = edit.tieneGps ? edit.latitud : null;
      _longitud = edit.tieneGps ? edit.longitud : null;
      _avenidaPrincipalCtrl.text = edit.avenidaPrincipal ?? '';
      _avenidaSecundariaCtrl.text = edit.avenidaSecundaria ?? '';
      _numeroCasaCtrl.text = edit.numeroCasa ?? '';
      _referenciaCtrl.text = edit.referencia;
      _detallesCtrl.text = edit.detalles ?? '';
    }
  }

  @override
  void dispose() {
    _avenidaPrincipalCtrl.dispose();
    _avenidaSecundariaCtrl.dispose();
    _numeroCasaCtrl.dispose();
    _referenciaCtrl.dispose();
    _detallesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProvincias() async {
    try {
      final provincias = await _service.getProvincias();
      if (!mounted) return;
      setState(() {
        _provincias = provincias;
        _loadingProvincias = false;
      });
      // Pre-cargar geo si estamos editando
      final edit = widget.editing;
      if (edit?.provinciaId != null) {
        final prov = provincias
            .where((p) => p.id == edit!.provinciaId)
            .firstOrNull;
        if (prov != null) _onProvinciaChanged(prov, preload: edit);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingProvincias = false);
    }
  }

  Future<void> _onProvinciaChanged(
    GeoItemModel? prov, {
    ProveedorDireccionModel? preload,
  }) async {
    setState(() {
      _selectedProvincia = prov;
      _selectedCanton = null;
      _selectedParroquia = null;
      _cantones = [];
      _parroquias = [];
      _loadingCantones = prov != null;
    });
    if (prov == null) return;
    try {
      final cantones = await _service.getCantones(prov.id);
      if (!mounted) return;
      final canton = preload != null
          ? cantones.where((c) => c.id == preload.cantonId).firstOrNull
          : null;
      setState(() {
        _cantones = cantones;
        _selectedCanton = canton;
        _loadingCantones = false;
      });
      if (canton != null) _onCantonChanged(canton, preload: preload);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingCantones = false);
    }
  }

  Future<void> _onCantonChanged(
    GeoItemModel? canton, {
    ProveedorDireccionModel? preload,
  }) async {
    setState(() {
      _selectedCanton = canton;
      _selectedParroquia = null;
      _parroquias = [];
      _loadingParroquias = canton != null;
    });
    if (canton == null) return;
    try {
      final parroquias = await _service.getParroquias(canton.id);
      if (!mounted) return;
      final parroquia = preload != null
          ? parroquias.where((p) => p.id == preload.parroquiaId).firstOrNull
          : null;
      setState(() {
        _parroquias = parroquias;
        _selectedParroquia = parroquia;
        _loadingParroquias = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingParroquias = false);
    }
  }

  Future<void> _abrirSelectorUbicacion() async {
    final result = await LocationPickerScreen.show(
      context,
      initialLat: _latitud,
      initialLng: _longitud,
    );
    if (result == null || !mounted) return;
    setState(() {
      _latitud = result.lat;
      _longitud = result.lng;
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_latitud == null || _longitud == null) {
      setState(() {
        _saveError = 'Selecciona la ubicación del negocio en el mapa.';
      });
      return;
    }
    final lat = _latitud!;
    final lng = _longitud!;

    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      final edit = widget.editing;
      if (edit == null) {
        await _service.createAddress(
          localProveedorId: widget.localProveedorId,
          tipoDireccion: _tipoDireccion,
          referencia: _referenciaCtrl.text.trim(),
          latitud: lat,
          longitud: lng,
          provinciaId: _selectedProvincia?.id,
          cantonId: _selectedCanton?.id,
          parroquiaId: _selectedParroquia?.id,
          avenidaPrincipal: _avenidaPrincipalCtrl.text.trim(),
          avenidaSecundaria: _avenidaSecundariaCtrl.text.trim(),
          numeroCasa: _numeroCasaCtrl.text.trim(),
          detalles: _detallesCtrl.text.trim(),
          coordenadaGoogleMaps: 'https://www.google.com/maps?q=$lat,$lng',
          esPrincipal: _esPrincipal,
        );
      } else {
        await _service.updateAddress(
          edit.id,
          tipoDireccion: _tipoDireccion,
          referencia: _referenciaCtrl.text.trim(),
          latitud: lat,
          longitud: lng,
          provinciaId: _selectedProvincia?.id,
          cantonId: _selectedCanton?.id,
          parroquiaId: _selectedParroquia?.id,
          avenidaPrincipal: _avenidaPrincipalCtrl.text.trim(),
          avenidaSecundaria: _avenidaSecundariaCtrl.text.trim(),
          numeroCasa: _numeroCasaCtrl.text.trim(),
          detalles: _detallesCtrl.text.trim(),
          coordenadaGoogleMaps: 'https://www.google.com/maps?q=$lat,$lng',
          esPrincipal: _esPrincipal,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = e.toString();
        _isSaving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.editing != null;
    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.6,
      maxChildSize: 0.97,
      expand: false,
      snap: true,
      snapSizes: const [0.92, 0.97],
      builder: (_, scrollController) {
        return Column(
          children: [
            const SheetDragHandle(),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing8),
                AppTheme.scale(context, AppTheme.spacing8),
                AppTheme.scale(context, AppTheme.spacing12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isEditing ? 'Editar dirección' : 'Nueva dirección',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 17),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: AppTheme.icon20),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, 32),
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildGpsSection(),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing20),
                      ),
                      _buildDividerLabel('DIRECCIÓN'),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing14),
                      ),
                      _buildTipoDireccionDropdown(),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing14),
                      ),
                      _buildGeoSection(),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _avenidaPrincipalCtrl,
                        label: 'Calle / Avenida principal',
                        hintText: 'Calle, avenida o sector principal',
                        maxLength: 150,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isNotEmpty && t.length > 150) {
                            return 'Máximo 150 caracteres';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _avenidaSecundariaCtrl,
                        label: 'Calle secundaria / intersección',
                        hintText: 'Calle, avenida o sector secundaria',
                        maxLength: 150,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isNotEmpty && t.length > 150) {
                            return 'Máximo 150 caracteres';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _numeroCasaCtrl,
                        label: 'Número de local / casa',
                        hintText: 'Ingresa el número de local o casa',
                        maxLength: 20,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isNotEmpty && t.length > 20) {
                            return 'Máximo 20 caracteres';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _referenciaCtrl,
                        label: 'Referencia',
                        hintText:
                            'Ingresa una referencia para encontrar esta dirección (calle, edificio, etc.)',
                        isRequired: true,
                        minLines: 1,
                        maxLines: 2,
                        maxLength: 300,
                        showCounter: true,
                        textCapitalization: TextCapitalization.sentences,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isEmpty) return 'Campo obligatorio';
                          if (t.length < 5) return 'Mínimo 5 caracteres';
                          if (t.length > 300) return 'Máximo 300 caracteres';
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _detallesCtrl,
                        label: 'Detalles adicionales',
                        hintText: 'Piso, oficina, etc.',
                        maxLength: 200,
                        textCapitalization: TextCapitalization.sentences,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isNotEmpty && t.length > 200) {
                            return 'Máximo 200 caracteres';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing14),
                      ),
                      SwitchListTile(
                        title: Text(
                          'Marcar como dirección principal',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 14),
                          ),
                        ),
                        value: _esPrincipal,
                        onChanged: (v) => setState(() => _esPrincipal = v),
                        activeThumbColor: AppTheme.primaryColor,
                        contentPadding: EdgeInsets.zero,
                      ),
                      if (_saveError != null) ...[
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        Container(
                          padding: EdgeInsets.all(
                            AppTheme.scale(context, AppTheme.spacing10),
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.errorColor.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(
                              AppTheme.radius10,
                            ),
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
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing16),
                      ),
                      CustomButton(
                        text: _isSaving
                            ? 'Guardando...'
                            : (isEditing
                                  ? 'Actualizar dirección'
                                  : 'Guardar dirección'),
                        isLoading: _isSaving,
                        isDisabled: _isSaving,
                        onPressed: _save,
                        customColor: AppTheme.primaryColor,
                        height: AppTheme.scale(
                          context,
                          AppTheme.buttonHeightLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // ── GPS section ──────────────────────────────────────────────────────────────

  Widget _buildGpsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDividerLabel('UBICACIÓN'),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        SizedBox(
          height: AppTheme.scale(context, 46),
          child: OutlinedButton.icon(
            onPressed: _abrirSelectorUbicacion,
            icon: const Icon(LucideIcons.mapPin, size: AppTheme.icon18),
            label: Text(
              _latitud != null
                  ? 'Ubicación seleccionada — toca para ajustar'
                  : 'Ubicar en el mapa',
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.primaryColor,
              side: const BorderSide(color: AppTheme.primaryColor),
            ),
          ),
        ),
        if (_latitud != null && _longitud != null) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          Row(
            children: [
              const Icon(
                LucideIcons.checkCircle,
                color: AppTheme.successColor,
                size: AppTheme.icon16,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                'Lat: ${_latitud!.toStringAsFixed(6)}  Lng: ${_longitud!.toStringAsFixed(6)}',
                style: AppTheme.caption,
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          LocationPreviewMap(
            key: ValueKey('${_latitud}_$_longitud'),
            lat: _latitud!,
            lng: _longitud!,
          ),
        ],
      ],
    );
  }

  // ── Geo section ──────────────────────────────────────────────────────────────

  Widget _buildGeoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingProvincias)
          _buildLoadingRow('Cargando provincias...')
        else
          AppFormDropdown<GeoItemModel>(
            value: _selectedProvincia,
            label: 'Provincia',
            isRequired: true,
            items: _provincias
                .map((p) => DropdownMenuItem(value: p, child: Text(p.nombre)))
                .toList(),
            onChanged: (v) => _onProvinciaChanged(v),
            validator: (v) => v == null ? 'Selecciona una provincia' : null,
          ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        if (_loadingCantones)
          _buildLoadingRow('Cargando cantones...')
        else
          AppFormDropdown<GeoItemModel>(
            value: _selectedCanton,
            label: 'Cantón',
            isRequired: true,
            enabled: _selectedProvincia != null && _cantones.isNotEmpty,
            items: _cantones
                .map((c) => DropdownMenuItem(value: c, child: Text(c.nombre)))
                .toList(),
            onChanged: (v) => _onCantonChanged(v),
            validator: (v) => v == null ? 'Selecciona un cantón' : null,
          ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        if (_loadingParroquias)
          _buildLoadingRow('Cargando parroquias...')
        else
          AppFormDropdown<GeoItemModel>(
            value: _selectedParroquia,
            label: 'Parroquia',
            isRequired: true,
            enabled: _selectedCanton != null && _parroquias.isNotEmpty,
            items: _parroquias
                .map((p) => DropdownMenuItem(value: p, child: Text(p.nombre)))
                .toList(),
            onChanged: (v) => setState(() => _selectedParroquia = v),
            validator: (v) => v == null ? 'Selecciona una parroquia' : null,
          ),
      ],
    );
  }

  Widget _buildTipoDireccionDropdown() {
    return AppFormDropdown<String>(
      value: _tipoDireccion,
      label: 'Tipo de dirección',
      isRequired: true,
      items: _tiposDireccion
          .map((t) => DropdownMenuItem(value: t.$1, child: Text(t.$2)))
          .toList(),
      onChanged: (v) {
        if (v != null) setState(() => _tipoDireccion = v);
      },
    );
  }

  Widget _buildDividerLabel(String label) {
    return Row(
      children: [
        Text(label, style: AppTheme.overline),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Expanded(child: Divider(color: AppTheme.border)),
      ],
    );
  }

  Widget _buildLoadingRow(String label) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing14),
      ),
      child: Row(
        children: [
          SizedBox(
            width: AppTheme.scale(context, AppTheme.spacing16),
            height: AppTheme.scale(context, AppTheme.spacing16),
            child: const CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
          Text(label, style: AppTheme.bodySmall),
        ],
      ),
    );
  }
}
