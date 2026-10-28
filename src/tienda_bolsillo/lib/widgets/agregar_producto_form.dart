import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_model.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class AgregarProductoForm extends StatefulWidget {
  final Function(ProductoOferta) onAgregar;
  final ProductoOferta? initialProducto;
  final String title;
  final String submitLabel;
  final bool showCard;
  final bool showSuccessDialog;
  final VoidCallback? onClose;

  const AgregarProductoForm({
    super.key,
    required this.onAgregar,
    this.initialProducto,
    this.title = 'Agregar Producto',
    this.submitLabel = 'Guardar y agregar',
    this.showCard = true,
    this.showSuccessDialog = true,
    this.onClose,
  });

  @override
  State<AgregarProductoForm> createState() => _AgregarProductoFormState();
}

class _AgregarProductoFormState extends State<AgregarProductoForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombreController;
  late final TextEditingController _descripcionController;
  late final TextEditingController _cantidadController;
  late final TextEditingController _precioController;
  late int _cantidad;

  bool get _isEditMode => widget.initialProducto != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialProducto;
    _nombreController = TextEditingController(text: initial?.nombre ?? '');
    _descripcionController = TextEditingController(
      text: initial?.descripcion ?? '',
    );
    _cantidadController = TextEditingController(
      text: (initial?.cantidad ?? 1).toString(),
    );
    _precioController = TextEditingController(
      text: initial != null ? initial.precioUnitario.toStringAsFixed(2) : '',
    );
    _cantidad = initial?.cantidad ?? 1;
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _descripcionController.dispose();
    _cantidadController.dispose();
    _precioController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SheetDragHandle(),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

        Row(
          children: [
            IconButton(
              onPressed: widget.onClose,
              icon: const Icon(LucideIcons.x),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
            Expanded(child: Text(widget.title, style: AppTheme.titleSmall)),
          ],
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),

        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nombreController,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 30,
                decoration: AppTheme.formInputDecoration(
                  'Nombre del producto',
                  LucideIcons.tag,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'El nombre es requerido';
                  }
                  if (v.trim().length > 30) {
                    return 'Máximo 30 caracteres';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),

              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _cantidadController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: AppTheme.formInputDecoration(
                        'Cantidad',
                        LucideIcons.listOrdered,
                      ),
                      onChanged: (v) {
                        final parsed = int.tryParse(v);
                        if (parsed != null && parsed > 0) {
                          setState(() => _cantidad = parsed);
                        }
                      },
                      validator: (v) {
                        final parsed = int.tryParse(v ?? '');
                        if (parsed == null || parsed <= 0) {
                          return 'Requerido';
                        }
                        return null;
                      },
                    ),
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                  _quantityButton(
                    icon: LucideIcons.minus,
                    onTap: _cantidad > 1
                        ? () => setState(() {
                            _cantidad -= 1;
                            _cantidadController.text = _cantidad.toString();
                          })
                        : null,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                  _quantityButton(
                    icon: LucideIcons.plus,
                    onTap: () => setState(() {
                      _cantidad += 1;
                      _cantidadController.text = _cantidad.toString();
                    }),
                  ),
                ],
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),

              TextFormField(
                controller: _precioController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                ],
                decoration: AppTheme.formInputDecoration(
                  'Precio unitario',
                  LucideIcons.dollarSign,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'El precio es requerido';
                  }
                  final parsed = double.tryParse(v.trim());
                  if (parsed == null || parsed <= 0) {
                    return 'Ingresa un valor válido';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),

              TextFormField(
                controller: _descripcionController,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 50,
                minLines: 1,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                decoration: AppTheme.formInputDecoration(
                  'Presentación del producto',
                  LucideIcons.info,
                ).copyWith(hintText: 'Kilo, Libra, Litro,.... '),
                validator: (v) {
                  if (v != null && v.length > 50) {
                    return 'Máximo 50 caracteres';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),

              CustomButton(
                text: widget.submitLabel,
                onPressed: _submit,
                height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
              ),
            ],
          ),
        ),
      ],
    );

    if (!widget.showCard) return content;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius10),
      ),
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
        child: content,
      ),
    );
  }

  Widget _quantityButton({
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    final disabled = onTap == null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: AppTheme.scale(context, 40),
        height: AppTheme.scale(context, 40),
        decoration: BoxDecoration(
          color: disabled ? AppTheme.surfaceSubtle : AppTheme.primaryColor,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: AppTheme.icon18,
          color: disabled ? AppTheme.textTertiary : AppTheme.white,
        ),
      ),
    );
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final descripcionTrimmed = _descripcionController.text.trim();
    final producto = ProductoOferta(
      nombre: _nombreController.text.trim(),
      descripcion: descripcionTrimmed.isEmpty ? null : descripcionTrimmed,
      precioUnitario: double.parse(_precioController.text.trim()),
      cantidad: int.parse(_cantidadController.text.trim()),
    );

    widget.onAgregar(producto);

    if (widget.showSuccessDialog) {
      AppDialog.success(
        context,
        title: 'Listo',
        message: _isEditMode
            ? 'Producto actualizado correctamente.'
            : 'Producto agregado a la oferta.',
      );
    }
  }
}
