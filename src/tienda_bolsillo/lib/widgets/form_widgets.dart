import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

// Radio y tamaños base de los campos (se escalan según pantalla en
// _fieldDecoration vía AppTheme.scale). Fuente y estilos de texto: AppTheme.
const double _fieldRadius = 14.0;
const double _fieldIconSize = 22.0;
const double _fieldPaddingHorizontal = 16;
const double _fieldPaddingVertical = 18;

InputDecoration _fieldDecoration({
  required BuildContext context,
  required String label,
  IconData? icon,
  bool isRequired = false,
  bool enabled = true,
  String? hintText,
  Widget? suffixIcon,
  Color? fillColor,
  bool showCounter = false,
}) {
  final effectiveFill =
      fillColor ?? (enabled ? AppTheme.white : AppTheme.surfaceSubtle);
  final radius = AppTheme.scale(context, _fieldRadius);
  final iconSize = AppTheme.scale(context, _fieldIconSize);
  final fieldPadding = EdgeInsets.symmetric(
    horizontal: AppTheme.scale(context, _fieldPaddingHorizontal),
    vertical: AppTheme.scale(context, _fieldPaddingVertical),
  );

  return InputDecoration(
    label: Text.rich(
      TextSpan(
        text: label,
        children: isRequired
            ? const [
                TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: AppTheme.errorColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ]
            : null,
      ),
      semanticsLabel: isRequired ? '$label, obligatorio' : label,
    ),
    hintText: hintText,
    hintStyle: AppTheme.caption,
    labelStyle: AppTheme.caption,
    floatingLabelStyle: AppTheme.caption,
    helperText: ' ',
    helperStyle: const TextStyle(fontSize: 0.1),
    errorStyle: AppTheme.caption,
    prefixIcon: icon != null
        ? Icon(icon, size: iconSize, color: AppTheme.textSecondary)
        : null,
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: effectiveFill,
    counterText: showCounter ? null : '',
    contentPadding: fieldPadding,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: const BorderSide(color: AppTheme.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: const BorderSide(color: AppTheme.border, width: 1.2),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: AppTheme.border.withValues(alpha: 0.5)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: const BorderSide(color: AppTheme.primaryColor, width: 2),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: const BorderSide(color: AppTheme.errorColor, width: 1.2),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: const BorderSide(color: AppTheme.errorColor, width: 2),
    ),
  );
}

/// Campo de texto de formulario reutilizable con estilo unificado de la app.
///
/// - [isRequired] agrega ' *' rojo al label para marcar campo obligatorio.
/// - [icon] es opcional; null = sin ícono de prefijo.
/// - [enabled] cambia el fondo (blanco ↔ gris) y deshabilita interacción.
class AppFormField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final bool isRequired;
  final TextInputType keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final bool obscureText;
  final int? maxLength;
  final int? maxLines;
  final int? minLines;
  final bool enabled;
  final String? hintText;
  final Widget? suffixIcon;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;
  final void Function(String)? onChanged;
  final void Function(String)? onFieldSubmitted;
  final bool showCounter;

  const AppFormField({
    super.key,
    required this.controller,
    required this.label,
    this.icon,
    this.isRequired = false,
    this.keyboardType = TextInputType.text,
    this.inputFormatters,
    this.validator,
    this.obscureText = false,
    this.maxLength,
    this.maxLines = 1,
    this.minLines,
    this.enabled = true,
    this.hintText,
    this.suffixIcon,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.focusNode,
    this.onChanged,
    this.onFieldSubmitted,
    this.showCounter = false,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      validator: validator,
      obscureText: obscureText,
      maxLength: maxLength,
      maxLines: obscureText ? 1 : maxLines,
      minLines: obscureText ? null : minLines,
      enabled: enabled,
      textCapitalization: textCapitalization,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      style: AppTheme.bodyMedium,
      decoration: _fieldDecoration(
        context: context,
        label: label,
        icon: icon,
        isRequired: isRequired,
        enabled: enabled,
        hintText: hintText,
        suffixIcon: suffixIcon,
        showCounter: showCounter,
      ),
    );
  }
}

/// Dropdown de formulario reutilizable con el estilo unificado de la app.
///
/// - [isRequired] agrega ' *' al label.
/// - [icon] es opcional.
/// - [enabled] bloquea la interacción y aplica fondo gris.
class AppFormDropdown<T> extends StatelessWidget {
  final T? value;
  final String label;
  final IconData? icon;
  final bool isRequired;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? Function(T?)? validator;
  final bool enabled;

  const AppFormDropdown({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.isRequired = false,
    required this.items,
    required this.onChanged,
    this.validator,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      initialValue: value,
      items: items,
      onChanged: enabled ? onChanged : null,
      isExpanded: true,
      isDense: true,
      itemHeight: null,
      style: AppTheme.bodyMedium,
      decoration: _fieldDecoration(
        context: context,
        label: label,
        icon: icon,
        isRequired: isRequired,
        enabled: enabled,
      ),
      validator: validator,
      icon: Icon(
        LucideIcons.chevronDown,
        size: AppTheme.scale(context, _fieldIconSize),
        color: AppTheme.textSecondary,
      ),
    );
  }
}

/// Selector de fecha con el mismo estilo visual que AppFormField y AppFormDropdown.
/// Usa un TextFormField de solo lectura internamente para una apariencia idéntica.
///
/// - [onTap] null → campo deshabilitado.
/// - [isRequired] muestra ' *' en el label.
/// - [dateFormat] por defecto `dd/MM/yyyy`.
class AppDateField extends StatefulWidget {
  final String label;
  final IconData? icon;
  final DateTime? value;
  final VoidCallback? onTap;
  final bool isRequired;
  final DateFormat? dateFormat;
  final String? placeholder;

  const AppDateField({
    super.key,
    required this.label,
    this.icon,
    required this.value,
    required this.onTap,
    this.isRequired = false,
    this.dateFormat,
    this.placeholder,
  });

  @override
  State<AppDateField> createState() => _AppDateFieldState();
}

class _AppDateFieldState extends State<AppDateField> {
  late final TextEditingController _ctrl;

  DateFormat get _fmt => widget.dateFormat ?? DateFormat('dd/MM/yyyy');

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.value != null ? _fmt.format(widget.value!) : '',
    );
  }

  @override
  void didUpdateWidget(AppDateField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) {
      _ctrl.text = widget.value != null ? _fmt.format(widget.value!) : '';
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return TextFormField(
      controller: _ctrl,
      readOnly: true,
      showCursor: false,
      onTap: widget.onTap,
      enabled: enabled,
      style: AppTheme.bodyMedium,
      decoration: _fieldDecoration(
        context: context,
        label: widget.label,
        icon: widget.icon,
        isRequired: widget.isRequired,
        hintText: widget.placeholder,
        enabled: enabled,
        suffixIcon: Icon(
          LucideIcons.calendar,
          size: AppTheme.icon18,
          color: enabled ? AppTheme.textSecondary : AppTheme.textTertiary,
        ),
      ),
    );
  }
}

class AppPickerField extends StatefulWidget {
  final String label;
  final IconData? icon;
  final String? value;
  final String? placeholder;
  final VoidCallback? onTap;
  final bool isRequired;
  final String? Function(String?)? validator;

  const AppPickerField({
    super.key,
    required this.label,
    this.icon,
    required this.value,
    this.placeholder,
    required this.onTap,
    this.isRequired = false,
    this.validator,
  });

  @override
  State<AppPickerField> createState() => _AppPickerFieldState();
}

class _AppPickerFieldState extends State<AppPickerField> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.value ?? '');
  }

  @override
  void didUpdateWidget(AppPickerField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) {
      _ctrl.text = widget.value ?? '';
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return TextFormField(
      controller: _ctrl,
      readOnly: true,
      showCursor: false,
      onTap: widget.onTap,
      enabled: enabled,
      validator: widget.validator,
      style: AppTheme.bodyMedium,
      decoration: _fieldDecoration(
        context: context,
        label: widget.label,
        icon: widget.icon,
        isRequired: widget.isRequired,
        hintText: widget.placeholder,
        enabled: enabled,
        suffixIcon: Icon(
          LucideIcons.chevronDown,
          size: AppTheme.scale(context, _fieldIconSize),
          color: enabled ? AppTheme.textSecondary : AppTheme.textTertiary,
        ),
      ),
    );
  }
}

/// Encabezado de sección de formulario en mayúsculas con estilo de la app.
///
/// Uso: `const FormSectionLabel('Datos personales')`
class FormSectionLabel extends StatelessWidget {
  final String text;
  const FormSectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(text.toUpperCase(), style: AppTheme.overline);
  }
}

/// Avatar de perfil circular con botón de cámara superpuesto en la esquina.
///
/// - [onTap] null deshabilita la interacción.
/// - [uploading] muestra spinner en lugar del ícono de cámara.
class ProfileAvatarEditor extends StatelessWidget {
  final String initials;
  final Uint8List? imageBytes;
  final double radius;
  final bool uploading;
  final VoidCallback? onTap;

  const ProfileAvatarEditor({
    super.key,
    required this.initials,
    this.imageBytes,
    this.radius = 36,
    this.uploading = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final badgeSize = AppTheme.scale(context, 24);
    return GestureDetector(
      onTap: uploading ? null : onTap,
      child: Stack(
        children: [
          UserAvatar(
            initials: initials,
            imageBytes: imageBytes,
            radius: radius,
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                color: uploading
                    ? AppTheme.textTertiary
                    : AppTheme.primaryColor,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.white, width: 2),
              ),
              child: uploading
                  ? Padding(
                      padding: EdgeInsets.all(
                        AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.white,
                      ),
                    )
                  : Icon(
                      LucideIcons.camera,
                      color: AppTheme.white,
                      size: AppTheme.scale(context, 12),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Par de botones Guardar (primario) y Cancelar (secundario) para formularios.
///
/// - [saving] deshabilita ambos botones y muestra spinner en Guardar.
/// - Los labels son personalizables.
class AppFormButtons extends StatelessWidget {
  final VoidCallback? onSave;
  final VoidCallback? onCancel;
  final bool saving;
  final String saveLabel;
  final String cancelLabel;

  const AppFormButtons({
    super.key,
    this.onSave,
    this.onCancel,
    this.saving = false,
    this.saveLabel = 'Guardar',
    this.cancelLabel = 'Cancelar',
  });

  @override
  Widget build(BuildContext context) {
    final buttonHeight = AppTheme.scale(context, AppTheme.buttonHeight);
    return Column(
      children: [
        CustomButton(
          text: saveLabel,
          onPressed: saving ? null : onSave,
          isLoading: saving,
          height: buttonHeight,
          boldText: true,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
        SizedBox(
          width: double.infinity,
          height: buttonHeight,
          child: OutlinedButton(
            onPressed: saving ? null : onCancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.textSecondary,
              side: const BorderSide(color: AppTheme.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.borderRadiusLarge),
              ),
            ),
            child: Text(
              cancelLabel,
              style: AppTheme.buttonLabel.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Campo de imagen reutilizable con dos estados:
/// - Vacío: fondo gris con icono y [placeholderText].
/// - Con imagen: imagen a pantalla completa con overlay "Cambiar foto".
///
/// Acepta imagen como [File] (recién seleccionada) o [Uint8List] (bytes
/// existentes); [File] tiene prioridad sobre [existingBytes].
class AppPhotoField extends StatelessWidget {
  /// Archivo recién seleccionado (tiene prioridad sobre [existingBytes]).
  final File? file;

  final Uint8List? existingBytes;

  final VoidCallback onTap;

  final bool isRequired;

  final String? label;

  final String placeholderText;

  final String changeText;

  final double emptyHeight;

  final double imageHeight;

  final VoidCallback? onViewImage;

  const AppPhotoField({
    super.key,
    this.file,
    this.existingBytes,
    required this.onTap,
    this.isRequired = false,
    this.label,
    this.placeholderText = 'Agregar foto',
    this.changeText = 'Cambiar foto',
    this.emptyHeight = 160,
    this.imageHeight = 220,
    this.onViewImage,
  });

  bool get _hasImage => file != null || existingBytes != null;

  ImageProvider get _imageProvider {
    if (file != null) return FileImage(file!);
    return MemoryImage(existingBytes!);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              0,
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing8),
            ),
            child: Text.rich(
              TextSpan(
                text: label!.toUpperCase(),
                style: AppTheme.overline,
                children: isRequired
                    ? const [
                        TextSpan(
                          text: ' *',
                          style: TextStyle(
                            color: AppTheme.errorColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ]
                    : null,
              ),
              semanticsLabel: isRequired ? '${label!}, obligatorio' : label,
            ),
          ),
        ],
        if (_hasImage)
          _buildWithImage(context)
        else
          GestureDetector(onTap: onTap, child: _buildEmpty(context)),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Container(
      height: AppTheme.scale(context, emptyHeight),
      color: AppTheme.surfaceSubtle,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.imagePlus,
              size: AppTheme.icon32,
              color: AppTheme.textTertiary,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            Text(
              placeholderText,
              style: AppTheme.caption.copyWith(color: AppTheme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWithImage(BuildContext context) {
    return SizedBox(
      height: AppTheme.scale(context, imageHeight),
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Imagen — tap para ver en grande si hay onViewImage
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onViewImage ?? onTap,
            child: Image(image: _imageProvider, fit: BoxFit.cover),
          ),
          // Overlay inferior — siempre abre el picker
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: GestureDetector(
              onTap: onTap,
              child: Container(
                padding: EdgeInsets.symmetric(
                  vertical: AppTheme.scale(context, AppTheme.spacing10),
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      AppTheme.black.withValues(alpha: 0.5),
                    ],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      changeText,
                      style: AppTheme.caption.copyWith(color: AppTheme.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Muestra un bottom sheet para elegir fuente de imagen (cámara o galería).
///
/// Retorna [ImageSource] elegido o null si el usuario cancela.
///
/// [title] opcional se muestra sobre las opciones (útil cuando el picker
/// aplica a un slot específico, p. ej. "Anverso" / "Reverso" de un documento).
Future<ImageSource?> showImageSourceSheet(
  BuildContext context, {
  String? title,
}) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTheme.dialogRadius),
      ),
    ),
    builder: (_) => SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetDragHandle(),
            if (title != null) ...[
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: AppTheme.scaleText(context, 15),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            ],
            ListTile(
              leading: Container(
                width: AppTheme.scale(context, 40),
                height: AppTheme.scale(context, 40),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppTheme.radius8),
                ),
                child: const Icon(
                  LucideIcons.camera,
                  color: AppTheme.primaryColor,
                ),
              ),
              title: const Text('Tomar foto'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: Container(
                width: AppTheme.scale(context, 40),
                height: AppTheme.scale(context, 40),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppTheme.radius8),
                ),
                child: const Icon(
                  LucideIcons.images,
                  color: AppTheme.primaryColor,
                ),
              ),
              title: const Text('Elegir de galería'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Capitaliza la primera letra del texto y la de cada salto de línea, sin
/// tocar el resto. Reemplaza a [TextCapitalization.sentences], que delega en
/// el teclado (Gboard) la detección de "inicio de oración" y en la práctica
/// capitaliza palabras al azar tras una autocorrección.
class SentenceStartCapitalizationFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final buffer = StringBuffer();
    var capitalizeNext = true;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '\n') {
        buffer.write(char);
        capitalizeNext = true;
        continue;
      }
      buffer.write(capitalizeNext ? char.toUpperCase() : char);
      capitalizeNext = false;
    }
    final formatted = buffer.toString();
    return formatted == text ? newValue : newValue.copyWith(text: formatted);
  }
}

/// Muestra un diálogo de éxito (nombre histórico: pese a lo que sugiere,
/// no es un SnackBar sino un [AppDialog.success]).
void showSuccessDialog(BuildContext context, String message) {
  AppDialog.success(context, title: 'Éxito', message: message);
}

/// Muestra un diálogo de error (nombre histórico: pese a lo que sugiere,
/// no es un SnackBar sino un [AppDialog.blocked]).
void showErrorDialog(BuildContext context, String message) {
  AppDialog.blocked(
    context,
    title: 'Algo salió mal',
    message: message,
    icon: LucideIcons.circleAlert,
  );
}

/// Selector de fecha con colores corporativos y botones en minúscula (Aceptar/Cancelar).
///
/// Usa este helper en lugar de [showDatePicker] directo para mantener coherencia
/// visual en toda la app.
Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) => showDatePicker(
  context: context,
  initialDate: initialDate,
  firstDate: firstDate,
  lastDate: lastDate,
  locale: const Locale('es', 'EC'),
  confirmText: 'Aceptar',
  cancelText: 'Cancelar',
  builder: (ctx, child) => Theme(
    data: Theme.of(ctx).copyWith(
      colorScheme: Theme.of(
        ctx,
      ).colorScheme.copyWith(primary: AppTheme.primaryColor),
    ),
    child: child!,
  ),
);
