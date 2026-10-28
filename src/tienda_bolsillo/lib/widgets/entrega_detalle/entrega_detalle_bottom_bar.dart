import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';

/// Contenido puro del `primaryAction` de `EntregaDetalleScreen` para el caso
/// por defecto (confirmar recepción / calificar). Sin marco propio (fondo,
/// sombra, `SafeArea`): eso ya lo provee `AppScaffold`. La decisión de si
/// corresponde mostrar algo va en [shouldShow], evaluada por el llamador
/// antes de construir el widget.
class EntregaDetalleBottomBar extends StatelessWidget {
  final bool processingAction;
  final VoidCallback onConfirm;
  final VoidCallback? onRate;
  final bool isCompleted;

  /// Reclamo del cliente sobre una entrega ya registrada. Va como acción
  /// secundaria: confirmar es lo esperado, reclamar es la excepción.
  final VoidCallback? onDispute;

  const EntregaDetalleBottomBar({
    super.key,
    required this.processingAction,
    required this.onConfirm,
    this.onRate,
    this.isCompleted = false,
    this.onDispute,
  });

  /// `false` cuando no hay nada que hacer acá: ni pendiente de confirmar, ni
  /// recién completado sin calificar.
  static bool shouldShow({
    required bool visible,
    required bool isCompleted,
    required bool hasRated,
  }) {
    if (!visible && !isCompleted) return false;
    if (isCompleted && hasRated) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomButton(
          text: isCompleted ? 'Calificar experiencia' : '¿Lo recibiste?',
          onPressed: isCompleted ? onRate : onConfirm,
          isLoading: processingAction,
          variant: isCompleted ? ButtonVariant.primary : ButtonVariant.green,
          height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
        ),
        if (onDispute != null)
          TextButton(
            onPressed: processingAction ? null : onDispute,
            child: Text(
              'Tuve un problema con este pedido',
              style: AppTheme.bodySmall.copyWith(
                color: AppTheme.errorColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}
