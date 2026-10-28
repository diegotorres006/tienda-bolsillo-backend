import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:intl/intl.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/transaccion_controller.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EditarTransaccionSheet extends StatefulWidget {
  final TransaccionResponse transaccion;
  final bool isAnulada;
  const EditarTransaccionSheet._({
    required this.transaccion,
    this.isAnulada = false,
  });

  static Future<bool?> show(
    BuildContext context, {
    required TransaccionResponse transaccion,
    bool isAnulada = false,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EditarTransaccionSheet._(
        transaccion: transaccion,
        isAnulada: isAnulada,
      ),
    );
  }

  @override
  State<EditarTransaccionSheet> createState() => _EditarTransaccionSheetState();
}

class _EditarTransaccionSheetState extends State<EditarTransaccionSheet> {
  late final TransaccionController _controller;
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _montoController;

  File? _selectedImage;
  DateTime? _selectedDate;
  bool _montoChanged = false;
  bool _fechaChanged = false;
  bool _imageChanged = false;

  @override
  void initState() {
    super.initState();
    _controller = TransaccionController();
    _montoController = TextEditingController(
      text: widget.transaccion.montoTotal.toStringAsFixed(2),
    );
    final fechaPago = widget.transaccion.fechaPago;
    _selectedDate = fechaPago != null ? DateTime.tryParse(fechaPago) : null;
  }

  @override
  void dispose() {
    _controller.dispose();
    _montoController.dispose();
    super.dispose();
  }

  bool get _hasChanges => _montoChanged || _fechaChanged || _imageChanged;

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await ImageCompressionService.pickOne(
        source: source,
        preset: ImagePreset.comprobante,
      );
      if (picked == null) return;

      final file = picked.file;
      final ok = await _controller.setComprobanteImage(file);
      if (!mounted) return;
      if (ok) {
        setState(() {
          _selectedImage = file;
          _imageChanged = true;
        });
      } else {
        showErrorDialog(
          context,
          'No se pudo procesar la imagen. Intenta seleccionarla de nuevo.',
        );
      }
    } catch (e) {
      if (mounted) showErrorDialog(context, AppErrorMessages.fromException(e));
    }
  }

  Future<void> _selectDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: AppTheme.primaryColor,
            onPrimary: AppTheme.white,
            surface: AppTheme.white,
            onSurface: AppTheme.textPrimary,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _fechaChanged = true;
        _controller.setFechaPago(picked.toIso8601String());
      });
    }
  }

  Widget _buildCurrentDataRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing4),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: AppTheme.caption.copyWith(color: AppTheme.textSecondary),
          ),
          Text(
            value,
            style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  String _formatFecha(String? fecha) {
    if (fecha == null || fecha.isEmpty) return '-';
    try {
      return DateFormat('dd/MM/yyyy').format(DateTime.parse(fecha));
    } catch (_) {
      return fecha;
    }
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _handleUpdate() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_hasChanges) {
      showSuccessDialog(context, 'No hay cambios para guardar.');
      return;
    }
    // Reenvío tras anulación: el backend rechaza actualizar una transacción
    // CANCELADO si no llega un comprobante nuevo — validarlo acá evita el
    // viaje redondo y un mensaje de error genérico.
    if (widget.isAnulada && !_imageChanged) {
      showErrorDialog(
        context,
        'Adjunta un nuevo comprobante para reenviar el pago.',
      );
      return;
    }

    if (_montoChanged) {
      final monto = double.tryParse(_montoController.text);
      if (monto != null) _controller.setMonto(monto);
    }

    final success = await _controller.updateTransaccion(widget.transaccion.id);
    if (!mounted) return;

    if (success) {
      showSuccessDialog(
        context,
        widget.isAnulada
            ? 'Comprobante enviado. El negocio lo revisará pronto.'
            : 'Transacción actualizada exitosamente.',
      );
      Navigator.of(context).pop(true);
    } else {
      showErrorDialog(
        context,
        _controller.errorMessage ?? 'Error al actualizar',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    // Actualizar/reenviar el comprobante es irreversible -- bloquea el
    // cierre del panel (swipe, tap afuera, back) mientras el controller
    // sigue en vuelo, para que el usuario no pueda "cancelar" creyendo que
    // no pasó nada cuando en realidad ya se procesó. ListenableBuilder (no
    // solo PopScope) porque _controller.isLoading cambia por notifyListeners
    // del controller, no por un setState de este State.
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => PopScope(
        canPop: !_controller.isLoading,
        child: _buildSheet(context, bottomInset),
      ),
    );
  }

  Widget _buildSheet(BuildContext context, double bottomInset) {
    return AppBottomSheet(
      maxHeightFraction: 0.92,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header: close + title
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing8),
                vertical: AppTheme.scale(context, AppTheme.spacing4),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(LucideIcons.x, color: AppTheme.textSecondary),
                    onPressed: _controller.isLoading
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      widget.isAnulada
                          ? 'Nuevo comprobante'
                          : 'Editar Transacción',
                      textAlign: TextAlign.center,
                      style: AppTheme.titleSmall,
                    ),
                  ),
                  SizedBox(width: AppTheme.scale(context, 48)),
                ],
              ),
            ),

            // Franja de estado
            Container(
              width: double.infinity,
              color: widget.isAnulada
                  ? AppTheme.errorColor.withValues(alpha: 0.10)
                  : AppTheme.warningColor.withValues(alpha: 0.14),
              padding: EdgeInsets.symmetric(
                vertical: AppTheme.scale(context, AppTheme.spacing10),
                horizontal: AppTheme.scale(context, AppTheme.spacing16),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.isAnulada ? LucideIcons.xCircle : LucideIcons.clock,
                    size: AppTheme.icon15,
                    color: widget.isAnulada
                        ? AppTheme.errorColor
                        : AppTheme.warningColor,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                  Text(
                    widget.isAnulada ? 'COMPROBANTE RECHAZADO' : 'PENDIENTE',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      fontWeight: FontWeight.w700,
                      color: widget.isAnulada
                          ? AppTheme.errorColor
                          : AppTheme.warningColor,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Monto: \$${widget.transaccion.montoTotal.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      fontWeight: FontWeight.w500,
                      color: widget.isAnulada
                          ? AppTheme.errorColor
                          : AppTheme.warningColor,
                    ),
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: AppTheme.border),

            Flexible(
              child: ListenableBuilder(
                listenable: _controller,
                builder: (context, _) {
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.scale(context, AppTheme.spacing16),
                      AppTheme.scale(context, AppTheme.spacing20),
                      AppTheme.scale(context, AppTheme.spacing16),
                      AppTheme.scale(context, AppTheme.spacing8),
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Datos actuales (colapsado por defecto)
                          Theme(
                            data: Theme.of(
                              context,
                            ).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: EdgeInsets.zero,
                              initiallyExpanded: false,
                              collapsedIconColor: AppTheme.textSecondary,
                              iconColor: AppTheme.textSecondary,
                              title: const Text(
                                'DATOS ACTUALES',
                                style: AppTheme.overline,
                              ),
                              children: [
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing6,
                                  ),
                                ),
                                _buildCurrentDataRow(
                                  'Monto',
                                  '\$${widget.transaccion.montoTotal.toStringAsFixed(2)}',
                                ),
                                _buildCurrentDataRow(
                                  'Método de pago',
                                  widget.transaccion.metodoPago,
                                ),
                                _buildCurrentDataRow(
                                  'Fecha de pago',
                                  _formatFecha(widget.transaccion.fechaPago),
                                ),
                                if (widget.transaccion.createdAt != null)
                                  _buildCurrentDataRow(
                                    'Registrado',
                                    _formatDateTime(
                                      widget.transaccion.createdAt!,
                                    ),
                                  ),
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing8),
                          ),
                          const FormSectionLabel('Modificar'),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                          AppFormField(
                            controller: _montoController,
                            label: 'Monto',
                            icon: LucideIcons.dollarSign,
                            isRequired: true,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d+\.?\d{0,2}'),
                              ),
                            ],
                            validator: (v) {
                              if (v == null || v.isEmpty) {
                                return 'Ingresa el monto';
                              }
                              final m = double.tryParse(v);
                              if (m == null || m <= 0) return 'Monto inválido';
                              return null;
                            },
                            onChanged: (_) {
                              if (!_montoChanged) {
                                setState(() => _montoChanged = true);
                              }
                            },
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                          AppDateField(
                            label: 'Fecha de pago',
                            isRequired: true,
                            value: _selectedDate,
                            onTap: _selectDate,
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing20),
                          ),
                          // Comprobante expandible
                          Theme(
                            data: Theme.of(
                              context,
                            ).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: EdgeInsets.zero,
                              initiallyExpanded: widget.isAnulada,
                              collapsedIconColor: AppTheme.textSecondary,
                              iconColor: AppTheme.textSecondary,
                              title: Text.rich(
                                TextSpan(
                                  text: widget.isAnulada
                                      ? 'NUEVO COMPROBANTE'
                                      : 'COMPROBANTE',
                                  style: AppTheme.overline.copyWith(
                                    color: widget.isAnulada
                                        ? AppTheme.errorColor
                                        : null,
                                  ),
                                  children: _selectedImage != null
                                      ? [
                                          TextSpan(
                                            text: '  ✓',
                                            style: AppTheme.overline.copyWith(
                                              color: AppTheme.successColor,
                                            ),
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                              children: [
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                                AppPhotoField(
                                  file: _selectedImage,
                                  placeholderText: widget.isAnulada
                                      ? 'Toca para subir nuevo comprobante'
                                      : 'Toca para agregar comprobante',
                                  onTap: () async {
                                    final source = await showImageSourceSheet(
                                      context,
                                    );
                                    if (source != null) _pickImage(source);
                                  },
                                  onViewImage: _selectedImage != null
                                      ? () => AppImageViewer.showFile(
                                          context,
                                          _selectedImage!,
                                        )
                                      : null,
                                  emptyHeight: 140,
                                  imageHeight: 200,
                                ),
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing24),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Botones fijos al fondo — horizontal, compactos
            ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => Padding(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing36),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: AppTheme.scale(
                          context,
                          AppTheme.buttonHeightXLarge,
                        ),
                        child: OutlinedButton(
                          onPressed: _controller.isLoading
                              ? null
                              : () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.textSecondary,
                            side: const BorderSide(color: AppTheme.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppTheme.borderRadiusLarge,
                              ),
                            ),
                          ),
                          child: Text(
                            'Cancelar',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: AppTheme.scaleText(context, 14),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    Expanded(
                      child: CustomButton(
                        text: widget.isAnulada
                            ? 'Enviar comprobante'
                            : 'Actualizar',
                        onPressed: (!_hasChanges || _controller.isLoading)
                            ? null
                            : _handleUpdate,
                        isLoading: _controller.isLoading,
                        height: AppTheme.scale(
                          context,
                          AppTheme.buttonHeightXLarge,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
