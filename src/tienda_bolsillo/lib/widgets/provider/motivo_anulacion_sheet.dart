import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Por qué el negocio rechaza un comprobante.
///
/// Tipificado y no texto libre: el cliente necesita saber qué corregir, y
/// antes volvía a subir el mismo comprobante porque nadie se lo decía.
enum MotivoAnulacion {
  ilegible('ILEGIBLE', 'No se lee el comprobante'),
  montoNoCoincide('MONTO_NO_COINCIDE', 'El monto no coincide'),
  noAcreditado('NO_ACREDITADO', 'No aparece acreditado aún'),
  referenciaDuplicada('REFERENCIA_DUPLICADA', 'Ese comprobante ya se usó'),
  otro('OTRO', 'Otro motivo');

  final String value;
  final String label;
  const MotivoAnulacion(this.value, this.label);

  static MotivoAnulacion? fromValue(String? value) {
    if (value == null) return null;
    for (final m in MotivoAnulacion.values) {
      if (m.value == value) return m;
    }
    return null;
  }
}

class MotivoAnulacionResult {
  final MotivoAnulacion motivo;
  final String? nota;

  const MotivoAnulacionResult(this.motivo, this.nota);
}

Future<MotivoAnulacionResult?> showMotivoAnulacionSheet(BuildContext context) {
  return showModalBottomSheet<MotivoAnulacionResult>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const _MotivoAnulacionSheet(),
  );
}

class _MotivoAnulacionSheet extends StatefulWidget {
  const _MotivoAnulacionSheet();

  @override
  State<_MotivoAnulacionSheet> createState() => _MotivoAnulacionSheetState();
}

class _MotivoAnulacionSheetState extends State<_MotivoAnulacionSheet> {
  MotivoAnulacion? _seleccionado;
  final _notaController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _notaController.dispose();
    super.dispose();
  }

  void _confirmar() {
    final motivo = _seleccionado;
    if (motivo == null) {
      setState(() => _error = 'Elige un motivo.');
      return;
    }
    final nota = _notaController.text.trim();
    // "Otro" sin explicación no le sirve al cliente: no sabría qué corregir.
    if (motivo == MotivoAnulacion.otro && nota.isEmpty) {
      setState(() => _error = 'Explica qué pasó con el comprobante.');
      return;
    }
    Navigator.pop(
      context,
      MotivoAnulacionResult(motivo, nota.isEmpty ? null : nota),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: '¿Por qué lo rechazas?',
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing15),
          AppTheme.scale(context, AppTheme.spacing6),
          AppTheme.scale(context, AppTheme.spacing15),
          AppTheme.scale(context, AppTheme.spacing18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'El cliente verá este motivo para poder corregirlo.',
              style: AppTheme.bodySmall,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            for (final motivo in MotivoAnulacion.values)
              _OpcionMotivo(
                motivo: motivo,
                seleccionado: _seleccionado == motivo,
                onTap: () => setState(() {
                  _seleccionado = motivo;
                  _error = null;
                }),
              ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            TextField(
              controller: _notaController,
              maxLines: 2,
              maxLength: 500,
              decoration: AppTheme.formInputDecoration(
                _seleccionado == MotivoAnulacion.otro
                    ? 'Explica qué pasó'
                    : 'Detalle para el cliente (opcional)',
                LucideIcons.notebookPen,
              ),
            ),
            if (_error != null)
              Text(
                _error!,
                style: AppTheme.bodySmall.copyWith(color: AppTheme.errorColor),
              ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing9)),
            CustomButton(
              text: 'Rechazar comprobante',
              customColor: AppTheme.errorColor,
              onPressed: _confirmar,
            ),
          ],
        ),
      ),
    );
  }
}

class _OpcionMotivo extends StatelessWidget {
  final MotivoAnulacion motivo;
  final bool seleccionado;
  final VoidCallback onTap;

  const _OpcionMotivo({
    required this.motivo,
    required this.seleccionado,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing6),
        ),
        child: Row(
          children: [
            Icon(
              seleccionado ? LucideIcons.circleCheck : LucideIcons.circle,
              size: AppTheme.scale(context, AppTheme.icon20),
              color: seleccionado
                  ? AppTheme.primaryColor
                  : AppTheme.textTertiary,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
            Expanded(
              child: Text(
                motivo.label,
                style: AppTheme.bodyMedium.copyWith(
                  fontWeight: seleccionado ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
