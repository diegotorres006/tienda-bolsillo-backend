import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:intl/intl.dart';

import '../config/theme/app_theme.dart';
import '../core/session/session_service.dart';
import '../models/cliente_model.dart';
import '../models/enums.dart';
import '../service/cliente_service.dart';
import '../widgets/custom_button.dart';
import '../widgets/form/strict_readonly_field.dart';
import '../widgets/form_widgets.dart';
import '../widgets/app_dialog.dart';
import 'verify_identity_screen.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EditarPerfilScreen extends StatefulWidget {
  const EditarPerfilScreen({super.key});

  @override
  State<EditarPerfilScreen> createState() => _EditarPerfilScreenState();
}

class _EditarPerfilScreenState extends State<EditarPerfilScreen> {
  final _service = ClienteService();
  final _dateFormat = DateFormat('dd/MM/yyyy');

  ClientePublicResponse? _cliente;
  bool _loading = true;
  bool _uploadingPhoto = false;
  String? _error;
  Uint8List? _avatarBytes;

  DateTime? _fechaConstitucion;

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
      _error = null;
      _avatarBytes = null;
    });
    try {
      final c = await _service.getAuthenticatedCustomer();
      if (!mounted) return;
      _fillControllers(c);
      SessionService().setClienteNivel(c.nivelRegistro);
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AppErrorMessages.fromException(e);
        _loading = false;
      });
    }
  }

  void _fillControllers(ClientePublicResponse c) {
    _fechaConstitucion = c.fechaConstitucion;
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
      final hasPhoto = _cliente?.fotoPerfilId != null;
      final newFotoId = hasPhoto
          ? await _service.updateProfileImage(b64)
          : await _service.createProfileImage(b64);
      if (!mounted) return;
      setState(() {
        _avatarBytes = bytes;
        _uploadingPhoto = false;
        // Usar el id que devolvió el propio upload en vez de refetchear al
        // cliente: si ese refetch fallara, _cliente.fotoPerfilId se
        // quedaría en null pese a que la foto sí se subió, y la próxima
        // subida llamaría createProfileImage en vez de updateProfileImage.
        if (_cliente != null) {
          _cliente = _cliente!.copyWithFotoPerfilId(newFotoId);
        }
      });
      showSuccessDialog(context, 'Foto de perfil actualizada.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
      showErrorDialog(context, AppErrorMessages.fromException(e));
    }
  }

  Future<void> _abrirVerificacionIdentidad(ClientePublicResponse c) async {
    final enviada = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => VerificarIdentidadScreen(cliente: c)),
    );
    if (enviada == true) _loadProfile();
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

    final c = _cliente;
    final isJuridica = (c?.tipoPersona ?? 'N') == 'J';
    final verificado = c?.nivelRegistro == NivelRegistroClienteEnum.n1Aprobado;
    final identidadEnviada = c?.tipoIdentificacion != null;

    return SingleChildScrollView(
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
                  initials: c?.iniciales ?? 'C',
                  imageBytes: _avatarBytes,
                  radius: AppTheme.scale(context, 36),
                  uploading: _uploadingPhoto,
                  onTap: _pickAndUploadPhoto,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing16)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c != null ? _buildNombreCompleto(c) : 'Cliente',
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

          // Los datos personales y de identidad solo existen una vez que el
          // cliente envió Nivel 1: mostrarlos vacíos ("Cliente"/"Pendiente")
          // duplicaba el aviso que ya da el botón "Verificar identidad".
          if (identidadEnviada) ...[
            const FormSectionLabel('Datos personales'),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            StrictReadOnlyField(
              label: 'Nombre completo',
              value: c != null ? _buildNombreCompleto(c) : '',
              icon: LucideIcons.user,
            ),
            if (!isJuridica) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              StrictReadOnlyField(
                label: 'Género',
                icon: LucideIcons.user,
                value: _sexoLabel(c?.sexo),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              StrictReadOnlyField(
                label: 'Fecha de nacimiento',
                icon: LucideIcons.cake,
                value: c?.fechaNacimiento != null
                    ? _dateFormat.format(c!.fechaNacimiento!)
                    : 'Pendiente',
              ),
            ],

            SizedBox(height: AppTheme.scale(context, 22)),
            const FormSectionLabel('Identificación'),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            StrictReadOnlyField(
              label: 'Tipo de identificación',
              icon: LucideIcons.idCard,
              value: _tipoIdentificacionLabel(c?.tipoIdentificacion),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            StrictReadOnlyField(
              label: 'Número de identificación',
              icon: LucideIcons.hash,
              value: c?.numeroIdentificacion ?? 'Pendiente',
            ),

            if (isJuridica) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
              StrictReadOnlyField(
                label: 'Fecha de constitución',
                icon: LucideIcons.building2,
                value: _fechaConstitucion != null
                    ? _dateFormat.format(_fechaConstitucion!)
                    : 'Pendiente',
              ),
            ],
          ],

          if (c != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
            CustomButton(
              text: verificado ? 'Actualizar identidad' : 'Verificar identidad',
              onPressed: () => _abrirVerificacionIdentidad(c),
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
    );
  }

  String _sexoLabel(String? sexo) {
    switch (sexo) {
      case 'M':
        return 'Masculino';
      case 'F':
        return 'Femenino';
      default:
        return 'Pendiente';
    }
  }

  String _tipoIdentificacionLabel(String? tipo) {
    switch (tipo) {
      case 'CEDULA':
        return 'Cédula';
      case 'PASAPORTE':
        return 'Pasaporte';
      case 'RUC':
        return 'RUC';
      default:
        return 'Pendiente';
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
}
