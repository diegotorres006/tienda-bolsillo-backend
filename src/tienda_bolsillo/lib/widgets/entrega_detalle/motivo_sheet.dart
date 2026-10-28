import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Hoja genérica "motivo + acción" para flujos de gestión de entrega
/// (registrar, anular, reportar incidencia, cancelar, abrir disputa).
///
/// Devuelve el texto ingresado (puede ser vacío) al confirmar, o `null` si
/// se cierra sin elegir nada o se usa la acción secundaria.
Future<String?> showMotivoSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String actionLabel,
  required Color actionColor,
  String? warning,
  String campoLabel = 'Motivo (opcional)',
  IconData campoIcono = LucideIcons.notebookPen,
  int maxLines = 3,
  TextInputType? keyboardType,
  int? maxLength,
  String? secondaryLabel,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => AppBottomSheet(
      title: title,
      child: MotivoSheetBody(
        message: message,
        warning: warning,
        actionLabel: actionLabel,
        actionColor: actionColor,
        campoLabel: campoLabel,
        campoIcono: campoIcono,
        maxLines: maxLines,
        keyboardType: keyboardType,
        maxLength: maxLength,
        secondaryLabel: secondaryLabel,
      ),
    ),
  );
}

class MotivoSheetBody extends StatefulWidget {
  final String message;
  final String? warning;
  final String actionLabel;
  final Color actionColor;
  final String campoLabel;
  final IconData campoIcono;
  final int maxLines;
  final TextInputType? keyboardType;
  final int? maxLength;

  /// Acción secundaria opcional: cierra el sheet devolviendo null para que el
  /// llamador ofrezca otra ruta (por ejemplo, registrar sin código).
  final String? secondaryLabel;

  const MotivoSheetBody({
    super.key,
    required this.message,
    required this.warning,
    required this.actionLabel,
    required this.actionColor,
    this.campoLabel = 'Motivo (opcional)',
    this.campoIcono = LucideIcons.notebookPen,
    this.maxLines = 3,
    this.keyboardType,
    this.maxLength,
    this.secondaryLabel,
  });

  @override
  State<MotivoSheetBody> createState() => _MotivoSheetBodyState();
}

class _MotivoSheetBodyState extends State<MotivoSheetBody> {
  final _motivoController = TextEditingController();

  @override
  void dispose() {
    _motivoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing20),
        AppTheme.scale(context, AppTheme.spacing8),
        AppTheme.scale(context, AppTheme.spacing20),
        AppTheme.scale(context, AppTheme.spacing24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message, style: AppTheme.bodySmall),
          if (widget.warning != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            Text(
              widget.warning!,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 13),
                color: AppTheme.errorColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
          TextField(
            controller: _motivoController,
            maxLines: widget.maxLines,
            keyboardType: widget.keyboardType,
            maxLength: widget.maxLength,
            decoration: AppTheme.formInputDecoration(
              widget.campoLabel,
              widget.campoIcono,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
          CustomButton(
            text: widget.actionLabel,
            customColor: widget.actionColor,
            onPressed: () =>
                Navigator.pop(context, _motivoController.text.trim()),
          ),
          if (widget.secondaryLabel != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.secondaryLabel!, style: AppTheme.bodySmall),
            ),
          ],
        ],
      ),
    );
  }
}
