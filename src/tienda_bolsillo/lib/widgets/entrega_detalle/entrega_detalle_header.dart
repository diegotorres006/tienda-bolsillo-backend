import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EntregaDetalleHeader extends StatelessWidget {
  final String counterpartName;
  final Uint8List? avatarBytes;
  final bool loadingChat;
  final VoidCallback? onChatTap;
  final Widget? callWidget;

  const EntregaDetalleHeader({
    super.key,
    required this.counterpartName,
    required this.loadingChat,
    this.avatarBytes,
    this.onChatTap,
    this.callWidget,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserAvatar(
                initials: counterpartName,
                imageBytes: avatarBytes,
                radius: AppTheme.scale(context, 24),
              ),
              const Spacer(),
              loadingChat
                  ? Padding(
                      padding: EdgeInsets.all(
                        AppTheme.scale(context, AppTheme.spacing6),
                      ),
                      child: SizedBox(
                        width: AppTheme.icon20,
                        height: AppTheme.icon20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.black,
                        ),
                      ),
                    )
                  : IgIconButton(
                      icon: LucideIcons.messageCircle,
                      label: 'Mensaje',
                      color: AppTheme.black,
                      size: AppTheme.icon20,
                      onTap: onChatTap,
                    ),
              if (callWidget != null) ...[
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                callWidget!,
              ],
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            counterpartName,
            style: AppTheme.titleSmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
