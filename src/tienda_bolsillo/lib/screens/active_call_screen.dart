import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/models/llamada_model.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Pantalla de llamada activa (Agora RTC): video remoto en pantalla completa,
/// local en overlay, y avatar/nombre/estado/cronómetro cuando no hay cámara.
class ActiveCallScreen extends StatefulWidget {
  static const routeName = '/active-call';
  const ActiveCallScreen({super.key});

  @override
  State<ActiveCallScreen> createState() => _ActiveCallScreenState();
}

class _ActiveCallScreenState extends State<ActiveCallScreen> {
  CallService? _callSvc;
  bool _navigationHandled = false;

  // Cronómetro de llamada activa
  DateTime? _activeAt;
  Timer? _callTimer;
  String _elapsed = '00:00';

  @override
  void initState() {
    super.initState();
    _callSvc = context.read<CallService>()..addListener(_onCallChanged);
    // setActiveScreenOpen() notifica listeners; no puede llamarse en initState
    // (buildScope bloqueado), se difiere al siguiente frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _callSvc!.setActiveScreenOpen(true);
      _onCallChanged();
    });
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    final svc = _callSvc;
    svc?.removeListener(_onCallChanged);
    if (svc != null) {
      // Diferir: no notificar mientras el árbol se desmonta.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        svc.setActiveScreenOpen(false);
      });
    }
    super.dispose();
  }

  void _onCallChanged() {
    if (!mounted || _callSvc == null || _navigationHandled) return;
    final s = _callSvc!.state;

    // Usa callStartTime del servicio para preservar el tiempo real aunque
    // el usuario haya salido y vuelto a esta pantalla.
    if (s == CallState.active && _activeAt == null) {
      _activeAt = _callSvc!.callStartTime ?? DateTime.now();
      _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final d = DateTime.now().difference(_activeAt!);
        final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
        final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
        setState(() => _elapsed = '$m:$sec');
      });
    }

    if (s == CallState.ended ||
        s == CallState.rejected ||
        s == CallState.timeout) {
      _callTimer?.cancel();
      _navigationHandled = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        _closeSelf();
      });
    } else if (s == CallState.idle && _navigationHandled == false) {
      _callTimer?.cancel();
      _navigationHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _closeSelf();
      });
    }
  }

  /// No usa `pop()` a ciegas: si hay un diálogo apilado encima, cerraría
  /// ese en vez de la pantalla de llamada.
  void _closeSelf() {
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if (route != null && route.isCurrent) {
      nav.pop();
    } else if (route != null) {
      nav.removeRoute(route);
    }
  }

  bool _isTerminalCallState(CallState s) =>
      s == CallState.ended ||
      s == CallState.rejected ||
      s == CallState.timeout ||
      s == CallState.idle;

  Future<void> _confirmarYColgar(CallService call) async {
    final confirmado = await AppDialog.confirm(
      context,
      title: 'Colgar llamada',
      message: '¿Deseas colgar la llamada en curso?',
      confirmLabel: 'Colgar',
      cancelLabel: 'Seguir en la llamada',
    );
    if (!confirmado) return;
    await call.endCall();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<CallService>(
      builder: (context, call, _) {
        final info = call.callInfo;
        final engine = call.state == CallState.active ? call.engine : null;
        final remoteUid = call.remoteUid;
        final canRenderVideo =
            remoteUid != null && engine != null && info != null;

        // Bloquea el back mientras la llamada sigue viva para no dejarla
        // activa en segundo plano sin UI para retomarla o colgar.
        return PopScope(
          canPop: _isTerminalCallState(call.state),
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _confirmarYColgar(call);
          },
          child: Scaffold(
            backgroundColor: AppTheme.black,
            body: SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // ── Fondo con gradiente sutil ─────────────────────────
                  const _BackgroundGradient(),

                  // ── Avatar/estado: siempre visible como fondo ─────────
                  _NoVideoCenter(call: call, info: info, elapsed: _elapsed),

                  // ── Video remoto: offset(0,1) = oculto abajo cuando la ──
                  // ── cámara remota está apagada, deja ver el avatar ──────
                  if (canRenderVideo)
                    AnimatedSlide(
                      offset: call.remoteVideoOn
                          ? Offset.zero
                          : const Offset(0, 1),
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.easeInOutCubic,
                      child: AgoraVideoView(
                        controller: VideoViewController.remote(
                          rtcEngine: engine,
                          canvas: VideoCanvas(uid: remoteUid),
                          connection: RtcConnection(channelId: info.channel!),
                        ),
                      ),
                    ),

                  // ── Video local (overlay esquina) ─────────────────────
                  if (call.isCameraOn && engine != null && info != null)
                    Positioned(
                      top: AppTheme.scale(context, AppTheme.spacing16),
                      right: AppTheme.scale(context, AppTheme.spacing16),
                      child: _LocalVideoOverlay(engine: engine, info: info),
                    ),

                  // ── Chip de nombre: solo cuando video remoto es visible ─
                  if (call.remoteVideoOn && canRenderVideo)
                    Positioned(
                      top: AppTheme.scale(context, AppTheme.spacing16),
                      left: AppTheme.scale(context, AppTheme.spacing16),
                      child: _NameChip(name: info.remoteName),
                    ),

                  // ── Banners de conexión ───────────────────────────────
                  if (call.hasConnectionIssue)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: const _ConnectionBanner(
                        message: 'Reconectando...',
                        showSpinner: true,
                      ),
                    )
                  else if (call.peerHasConnectionIssue)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: const _ConnectionBanner(
                        message: 'El otro participante perdió la conexión',
                        color: AppTheme.warningColor,
                      ),
                    ),

                  // ── Panel de controles ────────────────────────────────
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: switch (call.state) {
                      CallState.active => _ControlsPanel(call: call),
                      CallState.calling ||
                      CallState.connecting => _CancelCallPanel(call: call),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NoVideoCenter extends StatelessWidget {
  final CallService call;
  final ActiveCallInfo? info;
  final String elapsed;

  const _NoVideoCenter({
    required this.call,
    required this.info,
    required this.elapsed,
  });

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final name = info?.remoteName ?? '';
    final initials = _initials(name);
    final state = call.state;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // ── Avatar ────────────────────────────────────────────────
          _CallAvatar(initials: initials, pulsing: state == CallState.calling),
          SizedBox(height: AppTheme.scale(context, 28)),

          // ── Nombre ────────────────────────────────────────────────
          if (name.isNotEmpty)
            Text(
              name,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 15),
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),

          // ── Estado ────────────────────────────────────────────────
          _StateDisplay(state: state, elapsed: elapsed),
        ],
      ),
    );
  }
}

class _StateDisplay extends StatelessWidget {
  final CallState state;
  final String elapsed;

  const _StateDisplay({required this.state, required this.elapsed});

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case CallState.calling:
        return const _AnimatedDots(label: 'Llamando');

      case CallState.connecting:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: AppTheme.scale(context, AppTheme.spacing14),
              height: AppTheme.scale(context, AppTheme.spacing14),
              child: const CircularProgressIndicator(
                color: AppTheme.white,
                strokeWidth: 2,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
            Text(
              'Conectando...',
              style: TextStyle(
                color: AppTheme.white.withValues(alpha: 0.6),
                fontSize: AppTheme.scaleText(context, 15),
              ),
            ),
          ],
        );

      case CallState.active:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'En llamada',
              style: TextStyle(
                color: AppTheme.secondaryColor.withValues(alpha: 0.8),
                fontSize: AppTheme.scaleText(context, 13),
                letterSpacing: 0.8,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              elapsed,
              style: TextStyle(
                color: AppTheme.successOnDark,
                fontSize: AppTheme.scaleText(context, 36),
                fontWeight: FontWeight.w200,
                letterSpacing: 3,
              ),
            ),
          ],
        );

      case CallState.ended:
        return _ResultLabel(
          icon: LucideIcons.phoneOff,
          text: 'Llamada finalizada',
          color: AppTheme.successOnDark,
        );

      case CallState.rejected:
        return _ResultLabel(
          icon: LucideIcons.x,
          text: 'Llamada rechazada',
          color: AppTheme.errorColor.withValues(alpha: 0.8),
        );

      case CallState.timeout:
        return _ResultLabel(
          icon: LucideIcons.timerOff,
          text: 'Sin respuesta',
          color: AppTheme.warningColor.withValues(alpha: 0.8),
        );

      default:
        return const SizedBox.shrink();
    }
  }
}

class _ResultLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _ResultLabel({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: AppTheme.icon16),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: AppTheme.scaleText(context, 15),
          ),
        ),
      ],
    );
  }
}

class _CallAvatar extends StatefulWidget {
  final String initials;
  final bool pulsing;

  const _CallAvatar({required this.initials, required this.pulsing});

  @override
  State<_CallAvatar> createState() => _CallAvatarState();
}

class _CallAvatarState extends State<_CallAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _scale = Tween<double>(
      begin: 1.0,
      end: 1.06,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    if (widget.pulsing) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_CallAvatar old) {
    super.didUpdateWidget(old);
    if (widget.pulsing && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.pulsing && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.animateTo(0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _scale,
      builder: (_, _) => Transform.scale(
        scale: widget.pulsing ? _scale.value : 1.0,
        child: Container(
          width: AppTheme.scale(context, 112),
          height: AppTheme.scale(context, 112),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.callGreenDark,
            border: Border.all(
              color: AppTheme.secondaryColor.withValues(alpha: 0.5),
              width: 2.5,
            ),
          ),
          child: Center(
            child: Text(
              widget.initials,
              style: TextStyle(
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 40),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedDots extends StatefulWidget {
  final String label;
  const _AnimatedDots({required this.label});

  @override
  State<_AnimatedDots> createState() => _AnimatedDotsState();
}

class _AnimatedDotsState extends State<_AnimatedDots> {
  int _dots = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() => _dots = (_dots + 1) % 4);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      '${widget.label}${'.' * _dots}',
      style: TextStyle(
        color: AppTheme.white.withValues(alpha: 0.6),
        fontSize: AppTheme.scaleText(context, 15),
        letterSpacing: 0.5,
      ),
    );
  }
}

class _BackgroundGradient extends StatelessWidget {
  const _BackgroundGradient();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.callBackground, AppTheme.callBackgroundGreen],
        ),
      ),
    );
  }
}

class _NameChip extends StatelessWidget {
  final String name;
  const _NameChip({required this.name});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing12),
        vertical: AppTheme.scale(context, AppTheme.spacing6),
      ),
      decoration: BoxDecoration(
        color: AppTheme.overlayMedium,
        borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
      ),
      child: Text(
        name,
        style: TextStyle(
          color: AppTheme.white,
          fontSize: AppTheme.scaleText(context, 12),
        ),
      ),
    );
  }
}

class _LocalVideoOverlay extends StatelessWidget {
  final RtcEngine engine;
  final ActiveCallInfo info;

  const _LocalVideoOverlay({required this.engine, required this.info});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: AppTheme.scale(context, 100),
      height: AppTheme.scale(context, 140),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radius6),
        child: AgoraVideoView(
          controller: VideoViewController(
            rtcEngine: engine,
            canvas: const VideoCanvas(uid: 0),
          ),
        ),
      ),
    );
  }
}

class _CancelCallPanel extends StatelessWidget {
  final CallService call;
  const _CancelCallPanel({required this.call});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: AppTheme.scale(context, 32)),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [AppTheme.textPrimary, Colors.transparent],
        ),
      ),
      child: Center(child: _HangUpButton(onTap: call.endCall)),
    );
  }
}

class _ControlsPanel extends StatelessWidget {
  final CallService call;
  const _ControlsPanel({required this.call});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing20),
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [AppTheme.textPrimary, Colors.transparent],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _ControlButton(
            icon: call.isMuted ? LucideIcons.micOff : LucideIcons.mic,
            active: !call.isMuted,
            label: call.isMuted ? 'Activar mic' : 'Silenciar',
            onTap: call.toggleMute,
          ),
          _ControlButton(
            icon: call.isCameraOn ? LucideIcons.video : LucideIcons.videoOff,
            active: call.isCameraOn,
            label: call.isCameraOn ? 'Apagar cam' : 'Encender cam',
            onTap: call.toggleCamera,
          ),
          _HangUpButton(onTap: call.endCall),
          _ControlButton(
            icon: call.isSpeakerOn ? LucideIcons.volume2 : LucideIcons.volume1,
            active: call.isSpeakerOn,
            label: call.isSpeakerOn ? 'Auricular' : 'Altavoz',
            onTap: () => call.setSpeaker(!call.isSpeakerOn),
          ),
          _ControlButton(
            icon: LucideIcons.switchCamera,
            active: call.isCameraOn,
            label: 'Girar cam',
            onTap: call.isCameraOn ? call.flipCamera : () {},
          ),
        ],
      ),
    );
  }
}

class _HangUpButton extends StatelessWidget {
  final VoidCallback onTap;
  const _HangUpButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: AppTheme.scale(context, 68),
            height: AppTheme.scale(context, 68),
            decoration: const BoxDecoration(
              color: AppTheme.primaryColor,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              LucideIcons.phoneOff,
              color: AppTheme.white,
              size: AppTheme.icon32,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            'Colgar',
            style: TextStyle(
              color: AppTheme.white,
              fontSize: AppTheme.scaleText(context, 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  final String message;
  final bool showSpinner;
  final Color color;

  const _ConnectionBanner({
    required this.message,
    this.showSpinner = false,
    this.color = AppTheme.warningColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color.withValues(alpha: 0.92),
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing6),
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (showSpinner) ...[
            SizedBox(
              width: AppTheme.scale(context, AppTheme.spacing12),
              height: AppTheme.scale(context, AppTheme.spacing12),
              child: const CircularProgressIndicator(
                color: AppTheme.white,
                strokeWidth: 2,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
          ],
          Text(
            message,
            style: TextStyle(
              color: AppTheme.white,
              fontSize: AppTheme.scaleText(context, 13),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final bool active;
  final String label;
  final VoidCallback onTap;

  const _ControlButton({
    required this.icon,
    required this.active,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: AppTheme.scale(context, 52),
            height: AppTheme.scale(context, 52),
            decoration: BoxDecoration(
              color: active
                  ? AppTheme.white.withValues(alpha: 0.2)
                  : AppTheme.white.withValues(alpha: 0.1),
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? AppTheme.onDarkStrong : AppTheme.onDarkFaint,
              ),
            ),
            child: Icon(icon, color: AppTheme.white, size: AppTheme.icon24),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            label,
            style: TextStyle(
              color: AppTheme.white,
              fontSize: AppTheme.scaleText(context, 12),
            ),
          ),
        ],
      ),
    );
  }
}
