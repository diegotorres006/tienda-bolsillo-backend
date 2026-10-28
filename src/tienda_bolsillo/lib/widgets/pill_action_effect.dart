import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

/// Rojo pálido para el feedback de hover/presión de los botones de las
/// píldoras de acción (Pide, Oferta, Paga, Entrega, Recibe) -- el rojo de
/// marca aclarado hacia blanco, para que se note igual sobre fondo claro
/// u oscuro sin depender de la transparencia.
Color pillActionPaleRed() =>
    Color.lerp(AppTheme.primaryColor, Colors.white, 0.45)!;

class PillActionEffect extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool active) builder;

  const PillActionEffect({
    super.key,
    required this.onTap,
    required this.builder,
  });

  @override
  State<PillActionEffect> createState() => _PillActionEffectState();
}

class _PillActionEffectState extends State<PillActionEffect> {
  bool _active = false;

  void _setActive(bool value) {
    if (_active != value) setState(() => _active = value);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null;
    final active = _active && !disabled;
    return MouseRegion(
      onEnter: disabled ? null : (_) => _setActive(true),
      onExit: disabled ? null : (_) => _setActive(false),
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: disabled ? null : (_) => _setActive(true),
        onTapUp: disabled ? null : (_) => _setActive(false),
        onTapCancel: disabled ? null : () => _setActive(false),
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: active ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.builder(context, active),
        ),
      ),
    );
  }
}
