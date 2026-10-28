import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class BlurredCoverImage extends StatelessWidget {
  final ImageProvider image;
  final double blurSigma;
  final ImageErrorWidgetBuilder? errorBuilder;
  final BoxFit fit;

  const BlurredCoverImage({
    super.key,
    required this.image,
    this.blurSigma = 25,
    this.errorBuilder,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    if (fit == BoxFit.cover) {
      return Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: errorBuilder,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Image(
            image: image,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: errorBuilder,
          ),
        ),
        Container(color: AppTheme.black.withValues(alpha: 0.25)),
        Image(
          image: image,
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: errorBuilder,
        ),
      ],
    );
  }
}
