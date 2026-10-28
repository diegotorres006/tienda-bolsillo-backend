import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/document_attachment.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/banco_service.dart';
import 'package:tienda_bolsillo/service/cuenta_service.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/bank_picker_sheet.dart';
import 'package:tienda_bolsillo/widgets/document_upload_widget.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CuentaFormSheet extends StatefulWidget {
  final CuentaInfo? cuenta;
  const CuentaFormSheet._({this.cuenta});

  static Future<bool?> show(BuildContext context, {CuentaInfo? cuenta}) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CuentaFormSheet._(cuenta: cuenta),
    );
  }

  @override
  State<CuentaFormSheet> createState() => _CuentaFormSheetState();
}

class _CuentaFormSheetState extends State<CuentaFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _cuentaService = CuentaService();
  final _bancoService = BancoService();

  late final TextEditingController _numeroCuentaCtrl;
  late final TextEditingController _nombreTitularCtrl;
  late final TextEditingController _ciRucCtrl;
  late final TextEditingController _emailCtrl;

  int? _bancoId;
  String? _tipoCuenta;
  bool _saving = false;
  List<BancoInfo> _bancos = [];
  bool _loadingBancos = true;
  List<DocumentAttachment> _docsCert = [];

  bool get _isEditing => widget.cuenta != null;

  // Proveedores deben respaldar la cuenta con un documento; queda
  // PENDIENTE_VERIFICACION hasta que un admin la revise.
  bool get _requiereDocumento => !_isEditing && SessionService().isProveedor;

  @override
  void initState() {
    super.initState();
    final c = widget.cuenta;
    _numeroCuentaCtrl = TextEditingController(text: c?.numeroCuenta ?? '');
    _nombreTitularCtrl = TextEditingController(text: c?.nombreTitular ?? '');
    _ciRucCtrl = TextEditingController(text: c?.ciRuc ?? '');
    _emailCtrl = TextEditingController(text: c?.email ?? '');
    _bancoId = c?.bancoId;
    _tipoCuenta = c?.tipoCuenta;
    _fetchBancos();
  }

  @override
  void dispose() {
    _numeroCuentaCtrl.dispose();
    _nombreTitularCtrl.dispose();
    _ciRucCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchBancos() async {
    try {
      final bancos = await _bancoService.getBancos();
      if (mounted) {
        setState(() {
          _bancos = bancos;
          _loadingBancos = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingBancos = false);
    }
  }

  BancoInfo? get _bancoSeleccionado =>
      _bancos.where((b) => b.id == _bancoId).firstOrNull;

  Future<void> _openBancoSheet() async {
    if (_loadingBancos) return;
    final result = await BankPickerSheet.show(
      context,
      bancos: _bancos,
      selectedId: _bancoId,
    );
    if (!mounted) return;
    setState(() {
      _bancoId = result;
      final banco = _bancos.where((b) => b.id == result).firstOrNull;
      if (banco != null && !banco.esBanco && _tipoCuenta == 'CORRIENTE') {
        _tipoCuenta = 'AHORROS';
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_requiereDocumento && _docsCert.isEmpty) {
      AppDialog.blocked(
        context,
        title: 'Documento requerido',
        message:
            'Adjunta el certificado bancario o estado de cuenta que respalde esta cuenta.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final data = {
        'banco_id': _bancoId,
        'numero_cuenta': _numeroCuentaCtrl.text.trim(),
        'tipo_cuenta': _tipoCuenta,
        'nombre_titular': _nombreTitularCtrl.text.trim(),
        'ci_ruc': _ciRucCtrl.text.trim(),
        'email': _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
      };
      if (_isEditing) {
        await _cuentaService.updateCuenta(widget.cuenta!.id, data);
      } else if (_requiereDocumento) {
        await _cuentaService.createCuentaVerificacion(data, _docsCert);
      } else {
        await _cuentaService.createCuenta(data);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error',
          message: AppErrorMessages.fromException(e),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return AppBottomSheet(
      maxHeightFraction: 0.92,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing8),
                vertical: AppTheme.scale(context, AppTheme.spacing4),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(LucideIcons.x, color: AppTheme.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      _isEditing ? 'Editar cuenta' : 'Nueva cuenta bancaria',
                      textAlign: TextAlign.center,
                      style: AppTheme.titleSmall,
                    ),
                  ),
                  // Espacio igual al botón para centrar el título
                  SizedBox(width: AppTheme.scale(context, 48)),
                ],
              ),
            ),

            Divider(height: 1, color: AppTheme.border),

            // Cuerpo del formulario — siempre visible para evitar saltos de altura
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing20),
                  AppTheme.scale(context, AppTheme.spacing20),
                  AppTheme.scale(context, AppTheme.spacing20),
                  AppTheme.scale(context, AppTheme.spacing8),
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FormSectionLabel('Entidad bancaria'),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing10),
                      ),

                      AppPickerField(
                        label: 'Banco',
                        icon: LucideIcons.landmark,
                        isRequired: true,
                        placeholder: _loadingBancos
                            ? 'Cargando bancos...'
                            : 'Buscar y seleccionar tu banco',
                        value: _bancos
                            .where((b) => b.id == _bancoId)
                            .map((b) => b.nombreBanco)
                            .firstOrNull,
                        onTap: _loadingBancos ? null : _openBancoSheet,
                        validator: (_) =>
                            _bancoId == null ? 'Selecciona un banco' : null,
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormDropdown<String>(
                        value: _tipoCuenta,
                        label: 'Tipo de cuenta',
                        icon: LucideIcons.creditCard,
                        isRequired: true,
                        items: [
                          if (_bancoSeleccionado?.esBanco ?? true)
                            const DropdownMenuItem(
                              value: 'CORRIENTE',
                              child: Text('Corriente'),
                            ),
                          const DropdownMenuItem(
                            value: 'AHORROS',
                            child: Text('Ahorros'),
                          ),
                        ],
                        onChanged: (v) => setState(() => _tipoCuenta = v),
                        validator: (v) =>
                            v == null ? 'Selecciona el tipo' : null,
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing20),
                      ),
                      const FormSectionLabel('Datos de la cuenta'),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing10),
                      ),
                      AppFormField(
                        controller: _numeroCuentaCtrl,
                        label: 'Número de Cuenta',
                        icon: LucideIcons.hash,
                        isRequired: true,
                        keyboardType: TextInputType.number,
                        maxLength: 15,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(15),
                        ],
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Campo obligatorio';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing20),
                      ),
                      const FormSectionLabel('Datos del titular'),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing10),
                      ),
                      AppFormField(
                        controller: _nombreTitularCtrl,
                        label: 'Nombre del Titular',
                        icon: LucideIcons.user,
                        isRequired: true,
                        maxLength: 150,
                        textCapitalization: TextCapitalization.words,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[A-Za-zÁÉÍÓÚáéíóúÑñ ]'),
                          ),
                        ],
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Campo obligatorio';
                          }
                          if (!RegExp(
                            r'^[A-Za-zÁÉÍÓÚáéíóúÑñ ]+$',
                          ).hasMatch(v.trim())) {
                            return 'Solo letras y espacios';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _ciRucCtrl,
                        label: 'Cédula',
                        icon: LucideIcons.idCard,
                        isRequired: true,
                        hintText: 'número de cédula del titular',
                        keyboardType: TextInputType.number,
                        maxLength: 10,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Campo obligatorio';
                          }
                          if (!RegExp(r'^\d{10}$').hasMatch(v.trim())) {
                            return 'La cédula debe tener exactamente 10 dígitos';
                          }
                          return null;
                        },
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      AppFormField(
                        controller: _emailCtrl,
                        label: 'Email',
                        icon: LucideIcons.mail,
                        isRequired: true,
                        keyboardType: TextInputType.emailAddress,
                        maxLength: 100,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Campo obligatorio';
                          }
                          final email = v.trim();
                          if (!RegExp(r'^[\w\.-]+@[\w\.-]+$').hasMatch(email)) {
                            return 'Email debe tener un @ válido';
                          }
                          return null;
                        },
                      ),
                      if (_requiereDocumento) ...[
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing20),
                        ),
                        const FormSectionLabel('Documento de respaldo'),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing10),
                        ),
                        DocumentUploadWidget(
                          label: 'Certificado bancario',
                          description:
                              'La cuenta queda en revisión hasta que un administrador confirme el documento.',
                          attachments: _docsCert,
                          onChanged: (docs) => setState(() => _docsCert = docs),
                          photoMinCount: 1,
                          photoMaxCount: 1,
                        ),
                      ],
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing24),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Botón guardar fijo al fondo
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing20),
                AppTheme.scale(context, AppTheme.spacing8),
                AppTheme.scale(context, AppTheme.spacing20),
                AppTheme.scale(context, AppTheme.spacing24),
              ),
              child: CustomButton(
                text: _isEditing ? 'Guardar' : 'Registrar cuenta',
                onPressed: _saving ? null : _submit,
                isLoading: _saving,
                height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
                boldText: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
