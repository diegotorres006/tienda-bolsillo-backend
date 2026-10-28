import 'package:flutter/material.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/models/llamada_model.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'active_call_screen.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Pantalla de llamada entrante para el PROVEEDOR.
/// Se muestra cuando llega FCM de tipo incoming_call.
/// Se auto-cierra si el estado cambia a rejected/timeout/ended.
class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({super.key});

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnim;

  // Referencia al servicio para adjuntar/quitar listener
  CallService? _callSvc;
  // Flag para evitar múltiples navegaciones ante rápidos cambios de estado
  bool _navigationHandled = false;
  // Instancia del reproductor de tono (v4 usa instancia, no estático)
  final _ringtonePlayer = FlutterRingtonePlayer();

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _ringtonePlayer.playRingtone(looping: true, volume: 1.0);

    // Adjuntar listener después del primer frame (context disponible)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _callSvc = context.read<CallService>()..addListener(_onStateChanged);
      // Verificar estado inicial por si cambió antes de montar
      _onStateChanged();
    });
  }

  void _onStateChanged() {
    if (!mounted || _callSvc == null || _navigationHandled) return;
    final s = _callSvc!.state;

    // Auto-aceptar si fue solicitado desde el botón "Contestar" de la notificación
    if (s == CallState.ringing && _callSvc!.consumePendingAutoAccept()) {
      _doAutoAccept();
      return;
    }

    if (s == CallState.ended ||
        s == CallState.rejected ||
        s == CallState.timeout) {
      _navigationHandled = true;
      _ringtonePlayer.stop();
      cancelIncomingCallNotification();
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) _closeSelf();
      });
    } else if (s == CallState.idle && _navigationHandled == false) {
      _navigationHandled = true;
      _ringtonePlayer.stop();
      cancelIncomingCallNotification();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeSelf();
      });
    } else if (s == CallState.active || s == CallState.connecting) {
      _navigationHandled = true;
      _ringtonePlayer.stop();
      cancelIncomingCallNotification();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const ActiveCallScreen()),
          );
        }
      });
    }
  }

  /// Cierra esta pantalla por su propia ruta, no con `pop()` del tope del
  /// Navigator: si `acceptCall` falla, el diálogo de error se apila encima
  /// de esta pantalla en el mismo frame, y un `pop()` a ciegas cerraría el
  /// diálogo en vez de la llamada entrante, dejándola atascada.
  void _closeSelf() {
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if (route != null && route.isCurrent) {
      if (nav.canPop()) nav.pop();
    } else if (route != null) {
      nav.removeRoute(route);
    }
  }

  Future<void> _doAutoAccept() async {
    if (!mounted) return;
    try {
      await _callSvc!.acceptCall();
      // La navegación la maneja _onStateChanged cuando el estado cambia
    } catch (e) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error al contestar',
          message: AppErrorMessages.fromException(e),
        );
      }
    }
  }

  @override
  void dispose() {
    // Garantía final: si el tono sigue sonando por cualquier razón, pararlo
    _ringtonePlayer.stop();
    _callSvc?.removeListener(_onStateChanged);
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<CallService>(
      builder: (context, call, _) {
        final callerName = call.callInfo?.remoteName ?? 'Cliente';
        final isResult =
            call.state == CallState.ended ||
            call.state == CallState.rejected ||
            call.state == CallState.timeout;

        if (isResult) {
          return _CallResultScreen(state: call.state);
        }

        return Scaffold(
          backgroundColor: AppTheme.black,
          body: SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SizedBox(height: AppTheme.scale(context, 48)),

                // Avatar + nombre del llamante
                Column(
                  children: [
                    _PulsingRing(animation: _pulseAnim),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing24),
                    ),
                    Text(
                      callerName,
                      style: TextStyle(
                        color: AppTheme.white,
                        fontSize: AppTheme.scaleText(context, 28),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing8),
                    ),
                    Text(
                      call.state == CallState.ringing
                          ? 'Llamada entrante...'
                          : 'Conectando...',
                      style: TextStyle(
                        color: AppTheme.white.withValues(alpha: 0.7),
                        fontSize: AppTheme.scaleText(context, 16),
                      ),
                    ),
                  ],
                ),

                // Botones Aceptar / Rechazar
                Padding(
                  padding: EdgeInsets.only(bottom: AppTheme.scale(context, 56)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _CallButton(
                        icon: LucideIcons.phoneOff,
                        color: AppTheme.primaryColor,
                        label: 'Rechazar',
                        onTap: () => call.rejectCall(),
                      ),
                      _CallButton(
                        icon: LucideIcons.phoneCall,
                        color: AppTheme.secondaryColor,
                        label: 'Aceptar',
                        onTap: () async {
                          try {
                            await call.acceptCall();
                          } catch (e) {
                            if (context.mounted) {
                              AppDialog.blocked(
                                context,
                                title: 'Error al contestar',
                                message: AppErrorMessages.fromException(e),
                              );
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PulsingRing extends StatelessWidget {
  final Animation<double> animation;
  const _PulsingRing({required this.animation});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, _) => Transform.scale(
        scale: animation.value,
        child: Container(
          width: AppTheme.scale(context, 140),
          height: AppTheme.scale(context, 140),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.secondaryColor.withValues(alpha: 0.15),
            border: Border.all(
              color: AppTheme.secondaryColor.withValues(alpha: 0.4),
              width: 2,
            ),
          ),
          child: Center(
            child: CircleAvatar(
              radius: AppTheme.scale(context, 55),
              backgroundColor: AppTheme.secondaryColor,
              child: const Icon(
                LucideIcons.user,
                size: AppTheme.icon60,
                color: AppTheme.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallResultScreen extends StatelessWidget {
  final CallState state;
  const _CallResultScreen({required this.state});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String label, Color color) = switch (state) {
      CallState.rejected => (
        LucideIcons.phoneOff,
        'Llamada rechazada',
        AppTheme.errorColor,
      ),
      CallState.timeout => (
        LucideIcons.timerOff,
        'Sin respuesta',
        AppTheme.warningColor,
      ),
      _ => (LucideIcons.phoneOff, 'Llamada finalizada', AppTheme.successOnDark),
    };

    return Scaffold(
      backgroundColor: AppTheme.black,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: AppTheme.icon64),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: AppTheme.scaleText(context, 22),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const _CallButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: AppTheme.scale(context, 72),
            height: AppTheme.scale(context, 72),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: AppTheme.white, size: AppTheme.icon34),
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        Text(
          label,
          style: TextStyle(
            color: AppTheme.white,
            fontSize: AppTheme.scaleText(context, 13),
          ),
        ),
      ],
    );
  }
}
