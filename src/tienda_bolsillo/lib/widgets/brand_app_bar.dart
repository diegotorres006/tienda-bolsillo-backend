import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/notification_bell_widget.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';

class BrandAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? avatarInitials;
  final Uint8List? avatarBytes;
  final VoidCallback? onAvatarTap;

  final Widget? leading;

  const BrandAppBar({
    super.key,
    this.avatarInitials,
    this.avatarBytes,
    this.onAvatarTap,
    this.leading,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppTheme.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      leading: leading,
      titleSpacing: AppTheme.scale(context, AppTheme.spacing12),
      title: Row(
        children: [
          Image.asset(
            'lib/assets/logo.png',
            width: AppTheme.scale(context, AppTheme.brandLogoSize),
            height: AppTheme.scale(context, AppTheme.brandLogoSize),
            fit: BoxFit.contain,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'tienda',
                  style: TextStyle(
                    color: AppTheme.primaryColor,
                    fontSize: AppTheme.scaleText(context, 16),
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'bolsillo',
                  style: TextStyle(
                    color: AppTheme.primaryColor,
                    fontSize: AppTheme.scaleText(context, 16),
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Semantics(
          button: true,
          label: 'Tu perfil',
          child: GestureDetector(
            onTap: onAvatarTap,
            child: UserAvatar(
              initials: avatarInitials?.isNotEmpty == true
                  ? avatarInitials!
                  : '?',
              imageBytes: avatarBytes,
              radius: AppTheme.scale(context, AppTheme.avatarRadiusSM),
            ),
          ),
        ),
        NotificationBellWidget(),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
      ],
    );
  }
}
