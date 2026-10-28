import 'package:flutter/widgets.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class CircleIconBadge extends StatelessWidget {
  final Widget child;
  final double size;

  const CircleIconBadge({super.key, required this.child, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppTheme.scale(context, size),
      height: AppTheme.scale(context, size),
      decoration: const BoxDecoration(
        color: AppTheme.errorBackground,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}
