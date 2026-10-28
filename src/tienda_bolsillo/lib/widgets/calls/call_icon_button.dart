import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/pill_action_effect.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// [proveedorUsuarioId] es el usuario_id del proveedor (no proveedor.id).
/// [ensureConversacion], si se da, crea la conversación antes de llamar.
class CallIconButton extends StatelessWidget {
  final int proveedorUsuarioId;
  final String proveedorName;
  final int? conversacionId;
  final Future<int?> Function()? ensureConversacion;

  final bool flat;

  final Color color;

  final String? label;

  final double size;

  const CallIconButton({
    super.key,
    required this.proveedorUsuarioId,
    required this.proveedorName,
    this.conversacionId,
    this.ensureConversacion,
    this.flat = false,
    this.color = AppTheme.white,
    this.label,
    this.size = AppTheme.cardOverlayIconSize,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<CallService>(
      builder: (context, call, _) {
        final disabled = call.hasActiveCall;
        if (flat) {
          final baseColor = disabled ? color.withValues(alpha: 0.4) : color;
          return PillActionEffect(
            onTap: disabled ? null : () => _onTap(context, call),
            builder: (context, active) {
              final effectiveColor = active ? pillActionPaleRed() : baseColor;
              final icon = Icon(
                LucideIcons.video,
                color: effectiveColor,
                size: size,
              );
              return Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing5),
                ),
                // Ancho fijo -- mismo criterio que IgIconButton, para que
                // este botón quede simétrico con el resto de la píldora.
                child: label == null
                    ? icon
                    : SizedBox(
                        width: AppTheme.scale(context, 64),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            icon,
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing2,
                              ),
                            ),
                            Text(
                              label!,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: effectiveColor,
                                fontSize: AppTheme.scaleText(context, 12),
                                fontWeight: FontWeight.w700,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ],
                        ),
                      ),
              );
            },
          );
        }
        return GestureDetector(
          onTap: disabled ? null : () => _onTap(context, call),
          child: Container(
            width: AppTheme.scale(context, 36),
            height: AppTheme.scale(context, 36),
            decoration: BoxDecoration(
              color: disabled
                  ? AppTheme.border
                  : AppTheme.secondaryColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              LucideIcons.video,
              color: disabled ? AppTheme.textTertiary : AppTheme.secondaryColor,
              size: AppTheme.icon22,
            ),
          ),
        );
      },
    );
  }

  Future<void> _onTap(BuildContext context, CallService call) async {
    try {
      var convId = conversacionId;
      if (ensureConversacion != null) {
        convId = await ensureConversacion!();
        if (convId == null) {
          if (!context.mounted) return;
          AppDialog.blocked(
            context,
            title: 'Llamada no disponible',
            message: 'No se pudo iniciar la llamada con este negocio.',
          );
          return;
        }
      }
      if (!context.mounted) return;
      await call.initiateCall(
        proveedorUsuarioId: proveedorUsuarioId,
        proveedorName: proveedorName,
        conversacionId: convId,
        // Navegamos antes de que el servidor responda: la pantalla ya muestra
        // "Llamando..." mientras la REST se completa en segundo plano.
        // Si falla, _reset() pone estado idle y la pantalla se cierra sola.
        onReady: goToActiveCallScreen,
      );
    } catch (e) {
      if (!context.mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error de llamada',
        message: AppErrorMessages.fromException(e),
      );
    }
  }
}
