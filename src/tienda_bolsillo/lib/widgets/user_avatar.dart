import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class UserAvatar extends StatelessWidget {
  final Uint8List? imageBytes;

  final String initials;

  final double radius;

  final bool filled;

  const UserAvatar({
    super.key,
    required this.initials,
    this.imageBytes,
    this.radius = 40,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    if (imageBytes != null) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: MemoryImage(imageBytes!),
        onBackgroundImageError: (_, _) {},
        child: null,
      );
    }

    final label = initials.trim().length > 2
        ? initials.trim().substring(0, 2).toUpperCase()
        : initials.trim().toUpperCase();

    return CircleAvatar(
      radius: radius,
      backgroundColor: filled
          ? AppTheme.primaryColor
          : AppTheme.primaryColor.withValues(alpha: 0.10),
      child: Text(
        label,
        style: TextStyle(
          color: filled ? AppTheme.white : AppTheme.primaryColor,
          fontWeight: FontWeight.w700,
          fontSize: radius * 0.78,
        ),
      ),
    );
  }
}
