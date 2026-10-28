import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Resultado de un diálogo con tres acciones (ver [AppDialog.threeActions]).
enum ThreeWayDialogResult { primary, secondary, cancel }

/// Utilidades de diálogos reutilizables para la aplicación.
///
/// Variante visual minimalista compartida: sin íconos, título centrado,
/// mensaje debajo y botones apilados.
class AppDialog {
  AppDialog._();

  // ── Helpers de estilos reutilizables ────────────────────────────────────────

  static ShapeBorder get _shape => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
  );

  // ── Métodos públicos ─────────────────────────────────────────────────────────

  /// Diálogo de confirmación simple (Cancelar / Confirmar).
  ///
  /// Retorna [true] si el usuario confirma, [false] si cancela o cierra.
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirmar',
    String cancelLabel = 'Cancelar',
    Color confirmColor = AppTheme.errorColor,
    IconData? icon,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(title: title),
        content: SingleChildScrollView(
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: AppTheme.bodyMedium,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _TwoActionButtons(
            primaryLabel: confirmLabel,
            primaryColor: confirmColor,
            onPrimary: () => Navigator.pop(ctx, true),
            secondaryLabel: cancelLabel,
            onSecondary: () => Navigator.pop(ctx, false),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Diálogo de vista previa de una foto antes de confirmar su uso (ej. foto
  /// de perfil), con la misma variante visual que el resto de los diálogos.
  ///
  /// Retorna [true] si confirma, [false] si cancela o cierra.
  static Future<bool> photoPreview(
    BuildContext context, {
    required Uint8List imageBytes,
    String title = 'Vista previa',
    String message = '¿Usar esta foto de perfil?',
    String confirmLabel = 'Usar esta foto',
    String cancelLabel = 'Cancelar',
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(title: title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: AppTheme.bodyMedium,
              ),
              SizedBox(height: AppTheme.scale(ctx, AppTheme.spacing18)),
              CircleAvatar(
                radius: AppTheme.scale(ctx, 70),
                backgroundImage: MemoryImage(imageBytes),
              ),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _TwoActionButtons(
            primaryLabel: confirmLabel,
            primaryColor: AppTheme.primaryColor,
            onPrimary: () => Navigator.pop(ctx, true),
            secondaryLabel: cancelLabel,
            onSecondary: () => Navigator.pop(ctx, false),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Diálogo de advertencia con dos botones (Cancelar / Confirmar).
  ///
  /// Retorna [true] si el usuario confirma, [false] si cancela o cierra.
  static Future<bool> warn(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirmar',
    String cancelLabel = 'Cancelar',
    Color confirmColor = AppTheme.errorColor,
    IconData icon = LucideIcons.triangleAlert,
    Color iconColor = AppTheme.warningColor,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(title: title),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
          ),
          child: SingleChildScrollView(
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppTheme.bodyMedium,
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _TwoActionButtons(
            primaryLabel: confirmLabel,
            primaryColor: confirmColor,
            onPrimary: () => Navigator.pop(ctx, true),
            secondaryLabel: cancelLabel,
            onSecondary: () => Navigator.pop(ctx, false),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Muestra un diálogo "Próximamente" -- usar cuando una acción del
  /// usuario apunta a una función del producto que todavía no existe.
  static Future<void> comingSoon(
    BuildContext context, {
    required String message,
  }) {
    return blocked(
      context,
      title: 'Próximamente',
      message: message,
      icon: LucideIcons.hourglass,
    );
  }

  /// Diálogo bloqueante con un solo botón de acción.
  ///
  /// Útil para notificar restricciones de acceso o errores que requieren
  /// que el usuario tome nota antes de continuar.
  static Future<void> blocked(
    BuildContext context, {
    required String title,
    required String message,
    String actionLabel = 'Entendido',
    IconData icon = LucideIcons.lock,
    Color iconColor = AppTheme.warningColor,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(title: title),
        content: SingleChildScrollView(
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: AppTheme.bodyMedium,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _PrimaryActionButton(
            label: actionLabel,
            color: AppTheme.primaryColor,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  /// Diálogo de éxito con un botón de aceptar.
  static Future<void> success(
    BuildContext context, {
    required String title,
    required String message,
    String actionLabel = 'Aceptar',
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(title: title),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: AppTheme.bodyMedium,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _PrimaryActionButton(
            label: actionLabel,
            color: AppTheme.successColor,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  /// Diálogo informativo de zona sin cobertura (cliente o proveedor fuera de Cuenca).
  static Future<void> zonaNoDisponible(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: const _DialogTitle(title: 'Próximamente en tu ciudad'),
        content: const Text(
          'Por el momento, tienda bolsillo opera únicamente en Cuenca, Ecuador.\n\n'
          'Estamos trabajando para expandirnos a más ciudades y pronto estaremos disponibles en tu zona. Gracias por tu paciencia.',
          textAlign: TextAlign.center,
          style: AppTheme.bodyMedium,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _PrimaryActionButton(
            label: 'Entendido',
            color: AppTheme.infoColor,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  /// Diálogo de error de cobertura durante el registro de proveedor.
  ///
  /// No es dismissible: el usuario DEBE corregir su ubicación para continuar.
  static Future<void> fueraDeCuencaRegistro(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: const _DialogTitle(title: 'Ubicación fuera de cobertura'),
        content: const Text(
          'La ubicación de tu local debe estar dentro del área de Cuenca, Ecuador.\n\n'
          'Verifica que el GPS esté activo y que tu local se encuentre en Cuenca antes de continuar.',
          textAlign: TextAlign.center,
          style: AppTheme.bodyMedium,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _PrimaryActionButton(
            label: 'Entendido',
            color: AppTheme.errorColor,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  /// Diálogo de compromiso del proveedor antes de enviar una oferta ("Sello de Cumplimiento").
  ///
  /// Retorna [true] si acepta, [false] si cancela para revisar.
  static Future<bool> complianceCommitment(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(
          title: 'Sello de Cumplimiento',
          style: AppTheme.titleLarge.copyWith(color: AppTheme.successColor),
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.5,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Al enviar esta oferta, formalmente te comprometes con Cliente a cumplir con la entrega del producto cotizado en calidad, cantidad y en el tiempo acordado.',
                  textAlign: TextAlign.center,
                  style: AppTheme.label,
                ),
                SizedBox(height: AppTheme.scale(context, 20)),
                Container(
                  padding: EdgeInsets.all(AppTheme.scale(context, 12)),
                  decoration: BoxDecoration(
                    color: AppTheme.warningBackground,
                    borderRadius: BorderRadius.circular(
                      AppTheme.dialogButtonRadius,
                    ),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    'El incumplimiento afectará la reputación social de tu Sello "Mi Negocio Certificado".',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      color: AppTheme.warningColor,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _TwoActionButtons(
            primaryLabel: 'ACEPTO',
            primaryColor: AppTheme.successColor,
            onPrimary: () => Navigator.pop(ctx, true),
            secondaryLabel: 'Revisar oferta',
            onSecondary: () => Navigator.pop(ctx, false),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Diálogo informativo sobre el "Sello de Cumplimiento" para el cliente.
  static Future<void> complianceInfo(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(
          title: '¿Qué es el Sello de Cumplimiento?',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 18),
            fontWeight: FontWeight.w700,
            color: AppTheme.successColor,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Es una garantía de que el negocio se compromete a entregar tu pedido con la calidad, cantidad y tiempo acordados.',
              textAlign: TextAlign.center,
              style: AppTheme.bodyMedium,
            ),
            SizedBox(height: AppTheme.scale(ctx, AppTheme.spacing16)),
            const Text(
              'Si el negocio no cumple, su reputación se verá afectada, asegurando que solo los mejores comercios operen en la plataforma.',
              textAlign: TextAlign.center,
              style: AppTheme.caption,
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _PrimaryActionButton(
            label: 'Entendido',
            color: AppTheme.successColor,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  /// Diálogo con tres acciones apiladas: primaria (sólida), secundaria
  /// (contorno) y cancelar (texto).
  static Future<ThreeWayDialogResult> threeActions(
    BuildContext context, {
    required String title,
    required String message,
    required String primaryLabel,
    required Color primaryColor,
    required String secondaryLabel,
    String cancelLabel = 'Cancelar',
  }) async {
    final result = await showDialog<ThreeWayDialogResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(title: title),
        content: SingleChildScrollView(
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: AppTheme.bodyMedium,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _ThreeActionButtons(
            primaryLabel: primaryLabel,
            primaryColor: primaryColor,
            onPrimary: () => Navigator.pop(ctx, ThreeWayDialogResult.primary),
            secondaryLabel: secondaryLabel,
            onSecondary: () =>
                Navigator.pop(ctx, ThreeWayDialogResult.secondary),
            cancelLabel: cancelLabel,
            onCancel: () => Navigator.pop(ctx, ThreeWayDialogResult.cancel),
          ),
        ],
      ),
    );
    return result ?? ThreeWayDialogResult.cancel;
  }

  /// Diálogo de compromiso del cliente al aceptar una oferta.
  ///
  /// Retorna [true] si acepta, [false] si cancela para revisar.
  static Future<bool> clientAcceptanceCommitment(
    BuildContext context, {
    required String proveedor,
    required double monto,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: _shape,
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: _DialogTitle(
          title: 'Compromiso de Aceptación',
          style: AppTheme.titleLarge.copyWith(color: AppTheme.primaryColor),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Al aceptar la oferta de $proveedor por \$${monto.toStringAsFixed(2)}, te comprometes formalmente a realizar el pago y recibir el producto.',
              textAlign: TextAlign.center,
              style: AppTheme.label,
            ),
            SizedBox(height: AppTheme.scale(ctx, AppTheme.spacing16)),
            const Text(
              'Tu cumplimiento es vital para mantener la confianza en la comunidad de tienda bolsillo.',
              textAlign: TextAlign.center,
              style: AppTheme.caption,
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          _TwoActionButtons(
            primaryLabel: 'ACEPTO',
            primaryColor: AppTheme.primaryColor,
            onPrimary: () => Navigator.pop(ctx, true),
            secondaryLabel: 'Revisar',
            onSecondary: () => Navigator.pop(ctx, false),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

// ── Widgets privados auxiliares ────────────────────────────────────────────────

/// Título estándar de modal: solo texto centrado, sin ícono.
class _DialogTitle extends StatelessWidget {
  final String title;
  final TextStyle? style;

  const _DialogTitle({required this.title, this.style});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      textAlign: TextAlign.center,
      style: style ?? AppTheme.titleMedium,
    );
  }
}

/// Botón de acción primario de ancho completo para modales con un solo botón.
class _PrimaryActionButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onPressed;

  const _PrimaryActionButton({
    required this.label,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: AppTheme.white,
          minimumSize: const Size(double.infinity, AppTheme.dialogButtonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.dialogButtonRadius),
          ),
          elevation: 0,
        ),
        child: Text(label, style: AppTheme.dialogActionLabel),
      ),
    );
  }
}

/// Par de botones apilados para modales con dos acciones: el principal
/// arriba (sólido), el secundario abajo (texto).
class _TwoActionButtons extends StatelessWidget {
  final String primaryLabel;
  final Color primaryColor;
  final VoidCallback onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;

  const _TwoActionButtons({
    required this.primaryLabel,
    required this.primaryColor,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  static OutlinedBorder get _buttonShape => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTheme.dialogButtonRadius),
  );

  static const Size _buttonSize = Size(
    double.infinity,
    AppTheme.dialogButtonHeight,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: onPrimary,
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: AppTheme.white,
              elevation: 0,
              minimumSize: _buttonSize,
              shape: _buttonShape,
            ),
            child: Text(
              primaryLabel,
              textAlign: TextAlign.center,
              style: AppTheme.dialogActionLabel,
            ),
          ),
        ),
        const SizedBox(height: AppTheme.spacing8),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: onSecondary,
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.textSecondary,
              minimumSize: _buttonSize,
              shape: _buttonShape,
            ),
            child: Text(
              secondaryLabel,
              textAlign: TextAlign.center,
              style: AppTheme.dialogActionLabel,
            ),
          ),
        ),
      ],
    );
  }
}

/// Trío de botones apilados: primario (sólido), secundario (contorno) y
/// cancelar (texto).
class _ThreeActionButtons extends StatelessWidget {
  final String primaryLabel;
  final Color primaryColor;
  final VoidCallback onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;
  final String cancelLabel;
  final VoidCallback onCancel;

  const _ThreeActionButtons({
    required this.primaryLabel,
    required this.primaryColor,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    required this.cancelLabel,
    required this.onCancel,
  });

  static OutlinedBorder get _buttonShape => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTheme.dialogButtonRadius),
  );

  static const Size _buttonSize = Size(
    double.infinity,
    AppTheme.dialogButtonHeight,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: onPrimary,
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: AppTheme.white,
              elevation: 0,
              minimumSize: _buttonSize,
              shape: _buttonShape,
            ),
            child: Text(
              primaryLabel,
              textAlign: TextAlign.center,
              style: AppTheme.dialogActionLabel,
            ),
          ),
        ),
        const SizedBox(height: AppTheme.spacing8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: onSecondary,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.primaryColor,
              side: const BorderSide(color: AppTheme.primaryColor),
              minimumSize: _buttonSize,
              shape: _buttonShape,
            ),
            child: Text(
              secondaryLabel,
              textAlign: TextAlign.center,
              style: AppTheme.dialogActionLabel,
            ),
          ),
        ),
        const SizedBox(height: AppTheme.spacing8),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: onCancel,
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.textSecondary,
              minimumSize: _buttonSize,
              shape: _buttonShape,
            ),
            child: Text(
              cancelLabel,
              textAlign: TextAlign.center,
              style: AppTheme.dialogActionLabel,
            ),
          ),
        ),
      ],
    );
  }
}
