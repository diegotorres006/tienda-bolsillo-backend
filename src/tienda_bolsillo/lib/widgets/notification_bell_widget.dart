import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class NotificationBellWidget extends StatelessWidget {
  const NotificationBellWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.watch<NotificationService>().unreadCount;

    return IconButton(
      icon: Badge.count(
        count: unread,
        isLabelVisible: unread > 0,
        child: const Icon(LucideIcons.bell),
      ),
      onPressed: () {
        Navigator.pushNamed(context, AppRoutes.notifications);
      },
    );
  }
}
