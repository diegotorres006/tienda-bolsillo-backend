import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Se construye con [ShaderMask] en vez de un asset gif/lottie externo.
class BrandCameraIcon extends StatefulWidget {
  final double size;
  final IconData icon;

  const BrandCameraIcon({
    super.key,
    this.size = 36,
    this.icon = LucideIcons.camera,
  });

  @override
  State<BrandCameraIcon> createState() => _BrandCameraIconState();
}

class _BrandCameraIconState extends State<BrandCameraIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            return LinearGradient(
              colors: const [
                AppTheme.white,
                AppTheme.white,
                AppTheme.primaryColor,
                AppTheme.white,
                AppTheme.white,
              ],
              stops: const [0.0, 0.35, 0.5, 0.65, 1.0],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              transform: _SlidingGradientTransform(
                slidePercent: _controller.value,
              ),
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: Icon(widget.icon, size: widget.size, color: AppTheme.white),
    );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  final double slidePercent;

  const _SlidingGradientTransform({required this.slidePercent});

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    // Mapea slidePercent (0..1) a -1..1 para barrer el degradado de punta a punta.
    return Matrix4.translationValues(
      bounds.width * (slidePercent * 2 - 1),
      0.0,
      0.0,
    );
  }
}
