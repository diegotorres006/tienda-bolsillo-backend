import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:intl/intl.dart';

import '../config/theme/app_theme.dart';
import '../models/enums.dart';
import '../models/proveedor_model.dart';
import '../service/proveedor_service.dart';
import '../widgets/custom_button.dart';
import '../widgets/form/strict_readonly_field.dart';
import '../widgets/form_widgets.dart';
import '../widgets/app_dialog.dart';
import 'verificar_identidad_negocio_screen.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EditProviderProfileScreen extends StatefulWidget {
  const EditProviderProfileScreen({super.key});

  @override
  State<EditProviderProfileScreen> createState() =>
      _EditProviderProfileScreenState();
}

class _EditProviderProfileScreenState extends State<EditProviderProfileScreen> {
  final _service = ProveedorService();
  final _formKey = GlobalKey<FormState>();
  final _dateFormat = DateFormat('dd/MM/yyyy');

  ProveedorResponse? _proveedor;
  bool _loading = true;
  bool _editing = false;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _error;
  Uint8List? _avatarBytes;

  final _nombreComercialCtrl = TextEditingController();
  final _razonSocialCtrl = TextEditingController();
  final _primerNombreCtrl = TextEditingController();
  final _segundoNombreCtrl = TextEditingController();
  final _apellidoPaternoCtrl = TextEditingController();
  final _apellidoMaternoCtrl = TextEditingController();
  final _vendedorCtrl = TextEditingController();

  String? _sexoRepresentante;
  DateTime? _fechaNacimientoRepresentante;
  DateTime? _fechaInicioActividadComercial;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nombreComercialCtrl.dispose();
    _razonSocialCtrl.dispose();
    _primerNombreCtrl.dispose();
    _segundoNombreCtrl.dispose();
    _apellidoPaternoCtrl.dispose();
    _apellidoMaternoCtrl.dispose();
    _vendedorCtrl.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _error = null;
      _avatarBytes = null;
    });
    try {
      final p = await _service.getAuthenticatedProvider();
      if (!mounted) return;
      _fillControllers(p);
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AppErrorMessages.fromException(e);
        _loading = false;
      });
    }
  }

  void _fillControllers(ProveedorResponse p) {
    _nombreComercialCtrl.text = p.nombreComercial ?? '';
    _razonSocialCtrl.text = p.razonSocial ?? '';
    _primerNombreCtrl.text = p.primerNombreRepresentante ?? '';
    _segundoNombreCtrl.text = p.segundoNombreRepresentante ?? '';
    _apellidoPaternoCtrl.text = p.apellidoPaternoRepresentante ?? '';
    _apellidoMaternoCtrl.text = p.apellidoMaternoRepresentante ?? '';
    _vendedorCtrl.text = p.vendedorAsignado ?? '';
    _sexoRepresentante = p.sexoRepresentante;
    _fechaNacimientoRepresentante = p.fechaNacimientoRepresentante;
    _fechaInicioActividadComercial = p.fechaInicioActividadComercial;
  }

  void _enterEdit() => setState(() => _editing = true);

  void _cancelEdit() {
    if (_proveedor != null) _fillControllers(_proveedor!);
    setState(() => _editing = false);
  }

  Future<void> _pickAndUploadPhoto() async {
    final source = await showImageSourceSheet(context);
    if (source == null) return;

    final CompressedImage? foto;
    try {
      foto = await ImageCompressionService.pickOne(
        source: source,
        preset: ImagePreset.avatar,
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, AppErrorMessages.fromException(e));
      return;
    }
    if (foto == null || !mounted) return;

    final bytes = foto.bytes;
    final confirmed = await AppDialog.photoPreview(context, imageBytes: bytes);
    if (!confirmed) return;

    final b64 = foto.base64;
    setState(() => _uploadingPhoto = true);
    try {
      final hasPhoto = _proveedor?.fotoPerfilId != null;
      if (hasPhoto) {
        await _service.updateProfileImage(b64);
      } else {
        await _service.createProfileImage(b64);
      }
      if (!mounted) return;
      setState(() {
        _avatarBytes = bytes;
        _uploadingPhoto = false;
      });
      showSuccessDialog(context, 'Foto de perfil actualizada.');
      final updated = await _service.getAuthenticatedProvider();
      if (mounted) setState(() => _proveedor = updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
      showErrorDialog(context, AppErrorMessages.fromException(e));
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final p = _proveedor!;
    final payload = <String, dynamic>{};

    _addIfChanged(
      payload,
      'razon_social',
      _razonSocialCtrl.text.trim(),
      p.razonSocial ?? '',
    );
    _addIfChanged(
      payload,
      'nombre_comercial',
      _nombreComercialCtrl.text.trim(),
      p.nombreComercial ?? '',
    );

    _addIfChanged(
      payload,
      'primer_nombre_representante',
      _primerNombreCtrl.text.trim(),
      p.primerNombreRepresentante ?? '',
    );
    _addIfChanged(
      payload,
      'segundo_nombre_representante',
      _segundoNombreCtrl.text.trim(),
      p.segundoNombreRepresentante ?? '',
    );
    _addIfChanged(
      payload,
      'apellido_paterno_representante',
      _apellidoPaternoCtrl.text.trim(),
      p.apellidoPaternoRepresentante ?? '',
    );
    _addIfChanged(
      payload,
      'apellido_materno_representante',
      _apellidoMaternoCtrl.text.trim(),
      p.apellidoMaternoRepresentante ?? '',
    );
    _addIfChanged(
      payload,
      'vendedor_asignado',
      _vendedorCtrl.text.trim(),
      p.vendedorAsignado ?? '',
    );

    if (_sexoRepresentante != p.sexoRepresentante) {
      payload['sexo_representante'] = _sexoRepresentante;
    }

    if (_fechaNacimientoRepresentante != p.fechaNacimientoRepresentante) {
      payload['fecha_nacimiento_representante'] = _fechaNacimientoRepresentante
          ?.toIso8601String()
          .split('T')
          .first;
    }
    if (_fechaInicioActividadComercial != p.fechaInicioActividadComercial) {
      payload['fecha_inicio_actividad_comercial'] =
          _fechaInicioActividadComercial?.toIso8601String().split('T').first;
    }

    if (payload.isEmpty) {
      setState(() => _editing = false);
      AppDialog.warn(
        context,
        title: 'Sin cambios',
        message: 'No hay cambios para guardar.',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await _service.updateProvider(p.id, payload);
      if (!mounted) return;
      final updated = await _service.getAuthenticatedProvider();
      if (!mounted) return;
      _fillControllers(updated);
      setState(() {
        _proveedor = updated;
        _saving = false;
        _editing = false;
      });
      showSuccessDialog(context, 'Perfil actualizado correctamente.');
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, AppErrorMessages.fromException(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _abrirVerificacionIdentidad(ProveedorResponse p) async {
    final enviada = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => VerificarIdentidadNegocioScreen(proveedor: p),
      ),
    );
    if (enviada == true) _loadProfile();
  }

  void _addIfChanged(
    Map<String, dynamic> map,
    String key,
    String newVal,
    String oldVal,
  ) {
    if (newVal != oldVal) map[key] = newVal.isEmpty ? null : newVal;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: _buildAppBar(),
      body: _buildBody(),
    );
  }

  AppBar _buildAppBar() {
    if (_editing) {
      return AppBar(
        backgroundColor: AppTheme.primaryColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.x, color: AppTheme.white),
          onPressed: _cancelEdit,
        ),
        title: Text(
          'Editar perfil',
          style: AppTheme.titleMedium.copyWith(color: AppTheme.white),
        ),
        actions: const [],
      );
    }

    return AppBar(
      backgroundColor: AppTheme.primaryColor,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(
          LucideIcons.chevronLeft,
          color: AppTheme.white,
          size: AppTheme.icon20,
        ),
        onPressed: () => Navigator.pop(context),
      ),
      title: Text(
        'Mi Perfil',
        style: TextStyle(
          color: AppTheme.white,
          fontSize: AppTheme.scaleText(context, 18),
          fontWeight: FontWeight.w600,
        ),
      ),
      actions: [
        if (_proveedor != null)
          IconButton(
            icon: const Icon(LucideIcons.pencil, color: AppTheme.white),
            tooltip: 'Editar',
            onPressed: _enterEdit,
          ),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryColor),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, 32)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.wifiOff,
                size: AppTheme.icon64,
                color: AppTheme.textTertiary,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: AppTheme.bodyMuted,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              ElevatedButton.icon(
                onPressed: _loadProfile,
                icon: const Icon(LucideIcons.refreshCw),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    final p = _proveedor!;
    // Mismo criterio que EditarPerfilScreen (cliente): mostrar los campos
    // de identidad en modo lectura solo si ya se envió algo -- antes de
    // eso son puros campos vacíos/bloqueados que no aportan nada y solo
    // confunden (ver VerificarIdentidadNegocioScreen para el envío).
    final identidadEnviada = p.ruc != null || p.cedula != null;
    final verificado = p.estado == EstadoProveedorEnum.activo;
    // Representante legal solo aplica a Jurídica -- Natural no tiene
    // representante, es la misma persona dueña del negocio.
    final esJuridica = p.tipoPersona == 'J';

    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing20),
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing20),
              ),
              decoration: BoxDecoration(
                color: AppTheme.white,
                borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ProfileAvatarEditor(
                    initials: p.nombreComercial?[0].toUpperCase() ?? 'P',
                    imageBytes: _avatarBytes,
                    radius: 36,
                    uploading: _uploadingPhoto,
                    onTap: _pickAndUploadPhoto,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing16)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.razonSocial ?? 'Sin Razón Social',
                          style: AppTheme.titleSmall,
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        Text(
                          'Toca la foto para cambiarla',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),

            const FormSectionLabel('Datos comerciales'),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            StrictReadOnlyField(
              label: 'Razón social',
              value: p.razonSocial ?? 'Sin Razón Social',
              icon: LucideIcons.building2,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            AppFormField(
              controller: _nombreComercialCtrl,
              label: 'Nombre comercial',
              icon: LucideIcons.store,
              enabled: _editing,
              isRequired: true,
              validator: _editing
                  ? (v) => (v == null || v.trim().isEmpty)
                        ? 'Campo requerido'
                        : null
                  : null,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            StrictReadOnlyField(
              label: 'Fecha de inicio de actividad comercial',
              icon: LucideIcons.calendar,
              value: _fechaInicioActividadComercial != null
                  ? _dateFormat.format(_fechaInicioActividadComercial!)
                  : 'No definida',
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            AppFormField(
              controller: _vendedorCtrl,
              label: _vendedorCtrl.text.isEmpty
                  ? 'Vendedor/a ---'
                  : 'Vendedor/a asignado/a',
              icon: LucideIcons.headset,
              enabled: _editing,
            ),
            SizedBox(height: AppTheme.scale(context, 22)),

            if (identidadEnviada && esJuridica) ...[
              const FormSectionLabel('Representante legal'),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              StrictReadOnlyField(
                label: 'Nombre Completo del Representante',
                value:
                    '${p.primerNombreRepresentante ?? ''} ${p.segundoNombreRepresentante ?? ''} ${p.apellidoPaternoRepresentante ?? ''} ${p.apellidoMaternoRepresentante ?? ''}'
                        .trim(),
                icon: LucideIcons.user,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              StrictReadOnlyField(
                label: 'Fecha de nacimiento del representante',
                icon: LucideIcons.cake,
                value: _fechaNacimientoRepresentante != null
                    ? _dateFormat.format(_fechaNacimientoRepresentante!)
                    : 'No definida',
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              AppFormDropdown<String>(
                label: 'Género',
                icon: LucideIcons.user,
                value: _sexoRepresentante,
                enabled: _editing,
                items: const [
                  DropdownMenuItem(value: 'M', child: Text('Masculino')),
                  DropdownMenuItem(value: 'F', child: Text('Femenino')),
                ],
                onChanged: (v) => setState(() => _sexoRepresentante = v),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            ],
            StrictReadOnlyField(
              label: 'Estado de la cuenta',
              value: p.estado.value,
              icon: LucideIcons.shieldCheck,
            ),

            if (_editing) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),
              AppFormButtons(
                onSave: _save,
                onCancel: _cancelEdit,
                saving: _saving,
              ),
            ],

            if (!_editing) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),
              CustomButton(
                text: verificado
                    ? 'Actualizar identidad'
                    : 'Verificar identidad',
                onPressed: () => _abrirVerificacionIdentidad(p),
                leadingIcon: const Icon(
                  LucideIcons.idCard,
                  size: AppTheme.icon18,
                  color: AppTheme.white,
                ),
              ),
            ],

            SizedBox(height: AppTheme.scale(context, AppTheme.spacing18)),
          ],
        ),
      ),
    );
  }
}

class EditProviderNaturalProfileScreen extends EditProviderProfileScreen {
  const EditProviderNaturalProfileScreen({super.key});
}

class EditProviderJuridicoProfileScreen extends EditProviderProfileScreen {
  const EditProviderJuridicoProfileScreen({super.key});
}
