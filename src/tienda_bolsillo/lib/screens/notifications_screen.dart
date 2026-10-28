import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/notification_model.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/app_tab_filter.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final svc = context.read<NotificationService>();
      svc.fetchReminderPreferences();
      svc.fetchNotifications();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      final svc = context.read<NotificationService>();
      if (!svc.loading && !svc.isLoadingMore && svc.hasMore) {
        svc.fetchNotifications(loadMore: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<NotificationService>(
      builder: (context, svc, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Notificaciones'),
            leading: IconButton(
              icon: const Icon(LucideIcons.chevronLeft),
              tooltip: 'Volver',
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              IconButton(
                icon: const Icon(LucideIcons.slidersHorizontal),
                onPressed: () => _showFilterSheet(context, svc),
                tooltip: 'Filtros y recordatorios',
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
            ],
          ),
          body: Column(
            children: [
              const Divider(height: 1),
              _SubFilterBar(
                excluirFinalizadas: svc.excluirFinalizadas,
                onChanged: svc.setExcluirFinalizadas,
                supportsSubFilter: svc.supportsSubFilter,
                pendientesCount: svc.subFilterPendientesCount,
                todasCount: svc.subFilterTodasCount,
                unreadCount: svc.unreadCount,
                onMarkAllRead: svc.markAllRead,
              ),
              Expanded(
                child: svc.loading
                    ? const Center(child: CircularProgressIndicator())
                    : svc.items.isEmpty
                    ? const Center(
                        child: SizedBox(
                          height: AppTheme.emptyStateBoxHeight,
                          child: AppEmptyState(
                            icon: LucideIcons.bell,
                            title: 'Sin notificaciones',
                            subtitle:
                                'Aquí aparecerán tus alertas y actualizaciones.',
                            circleBackground: false,
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: _scrollController,
                        itemCount:
                            svc.items.length + (svc.isLoadingMore ? 1 : 0),
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 72),
                        itemBuilder: (ctx, i) {
                          if (i == svc.items.length) {
                            return Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: AppTheme.scale(
                                  ctx,
                                  AppTheme.spacing16,
                                ),
                              ),
                              child: const Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          return _NotificationTile(
                            item: svc.items[i],
                            onTap: () => _onTap(svc, svc.items[i]),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showFilterSheet(BuildContext context, NotificationService svc) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _NotificationFilterSheet(svc: svc),
    );
  }

  void _onTap(NotificationService svc, NotificationModel n) {
    svc.markRead(n.id);
    final navigated = _handleNavigation(n);
    // La navegación real ocurre en el shell, detrás de esta pantalla (ver
    // ShellNavigationSignal): sin este pop, quedaba tapando el destino ya
    // posicionado y parecía que el tap no hacía nada.
    if (navigated && mounted) Navigator.of(context).pop();
  }

  // Delegan en las mismas funciones que usan el tap en notificaciones push
  // (background/foreground) y el cold start — ver
  // service/inicializar_app_notificaciones.dart. Antes esta pantalla tenía
  // su propia copia de esta lógica, que había divergido de la de push.
  //
  // Devuelve si la notificación efectivamente disparó una navegación (para
  // que `_onTap` sepa si cerrar esta pantalla o no).
  bool _handleNavigation(NotificationModel n) {
    final data = n.data;
    if (data == null) return false;

    switch (n.type) {
      case NotificationType.newOffer:
      case NotificationType.offerUpdated:
        navigateToOfertaDetalle(data);
      case NotificationType.newRequest:
        navigateToNewRequest(data);
      case NotificationType.offerAccepted:
        navigateToOfferAccepted(data);
      case NotificationType.requestUpdated:
        navigateToRequestUpdated(data);
      case NotificationType.transactionValidated:
      case NotificationType.transactionRejected:
      case NotificationType.deliveryStatusUpdated:
      case NotificationType.deliveryConfirmationReminderClient:
      case NotificationType.deliveryPreparationReminderProvider:
      case NotificationType.lowRatingReceived:
      case NotificationType.newLocalPaymentOrder:
      case NotificationType.orderConfirmed:
        navigateToEntregaDetalle(data);
      case NotificationType.deliveryConfirmed:
        navigateToCalificacion(data);
      case NotificationType.newPaymentVoucher:
        navigateToPagosProveedor();
      case NotificationType.offerRetracted:
        navigateToOfertaRetirada();
      case NotificationType.chatMessage:
      case NotificationType.callIncoming:
      case NotificationType.callMissed:
      case NotificationType.callRejected:
      case NotificationType.callAccepted:
        navigateToChatFromNotification(data);
      // Sin Entrega todavía (falta que el proveedor valide el comprobante)
      // ni pantalla propia — igual que "general", solo marca como leída.
      case NotificationType.paymentSubmitted:
      case NotificationType.general:
        return false;
    }
    return true;
  }
}

class _NotificationFilterSheet extends StatefulWidget {
  final NotificationService svc;
  const _NotificationFilterSheet({required this.svc});

  @override
  State<_NotificationFilterSheet> createState() =>
      _NotificationFilterSheetState();
}

class _NotificationFilterSheetState extends State<_NotificationFilterSheet> {
  @override
  Widget build(BuildContext context) {
    final svc = widget.svc;
    final showClientReminderToggle = SessionService().isClienteFinal;
    final showProviderReminderToggle = SessionService().isProveedor;
    final hasReminderToggles =
        showClientReminderToggle || showProviderReminderToggle;

    final isProveedor = SessionService().isProveedor;
    final isCliente = SessionService().isClienteFinal;
    final visibleFilters = NotificationFilter.values
        .where((f) => f != NotificationFilter.proveedor || isProveedor)
        .where((f) => f != NotificationFilter.cliente || isCliente)
        .toList();

    final selectedFilter = visibleFilters.contains(svc.activeFilter)
        ? svc.activeFilter
        : visibleFilters.first;

    return AppBottomSheet(
      maxHeightFraction: 0.7,
      title: 'Filtros y Recordatorios',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing20),
                AppTheme.scale(context, AppTheme.spacing10),
                AppTheme.scale(context, AppTheme.spacing20),
                AppTheme.scale(context, AppTheme.spacing30),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tipo de notificación',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 13),
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                  DropdownButtonFormField<NotificationFilter>(
                    initialValue: selectedFilter,
                    style: AppTheme.bodyLarge,
                    decoration: InputDecoration(
                      prefixIcon: Icon(
                        _filterIcon(selectedFilter),
                        size: AppTheme.icon20,
                        color: AppTheme.primaryColor,
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing12),
                        vertical: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      isDense: true,
                    ),
                    items: visibleFilters
                        .map(
                          (f) => DropdownMenuItem<NotificationFilter>(
                            value: f,
                            child: Text(f.label),
                          ),
                        )
                        .toList(),
                    onChanged: (f) {
                      if (f != null) {
                        svc.setFilter(f);
                        setState(() {});
                      }
                    },
                  ),
                  if (hasReminderToggles) ...[
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing24),
                    ),
                    Text(
                      'Preferencias de avisos',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 13),
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing8),
                    ),
                    if (showClientReminderToggle)
                      _buildReminderToggle(
                        title: 'Recordatorios de confirmación',
                        subtitle: 'Recibir avisos para confirmar entregas',
                        value: svc.deliveryClientRemindersEnabled,
                        onChanged: (v) =>
                            svc.updateReminderPreferences(clientEnabled: v),
                      ),
                    if (showProviderReminderToggle)
                      _buildReminderToggle(
                        title: 'Recordatorios de despacho',
                        subtitle: 'Recibir avisos de pedidos por preparar',
                        value: svc.deliveryProviderRemindersEnabled,
                        onChanged: (v) =>
                            svc.updateReminderPreferences(providerEnabled: v),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReminderToggle({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      dense: true,
      value: value,
      onChanged: widget.svc.preferencesLoading
          ? null
          : (v) {
              onChanged(v);
              setState(() {});
            },
      activeThumbColor: AppTheme.primaryColor,
      title: Text(
        title,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 14),
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(subtitle, style: AppTheme.caption),
    );
  }

  IconData _filterIcon(NotificationFilter f) => switch (f) {
    NotificationFilter.todas => LucideIcons.inbox,
    NotificationFilter.llamadas => LucideIcons.phoneCall,
    NotificationFilter.cliente => LucideIcons.shoppingBag,
    NotificationFilter.proveedor => LucideIcons.clipboardList,
    NotificationFilter.chat => LucideIcons.messageCircle,
  };
}

class _SubFilterBar extends StatelessWidget {
  final bool excluirFinalizadas;
  final void Function(bool) onChanged;
  final bool supportsSubFilter;
  final int? pendientesCount;
  final int? todasCount;
  final int unreadCount;
  final VoidCallback onMarkAllRead;

  const _SubFilterBar({
    required this.excluirFinalizadas,
    required this.onChanged,
    required this.supportsSubFilter,
    required this.pendientesCount,
    required this.todasCount,
    required this.unreadCount,
    required this.onMarkAllRead,
  });

  @override
  Widget build(BuildContext context) {
    final markAllButton = TextButton.icon(
      onPressed: unreadCount > 0 ? onMarkAllRead : null,
      icon: Icon(
        LucideIcons.checkCheck,
        size: AppTheme.icon16,
        color: unreadCount > 0 ? AppTheme.primaryColor : AppTheme.textTertiary,
      ),
      label: Text(
        'Marcar todas como leídas',
        style: AppTheme.caption.copyWith(
          color: unreadCount > 0
              ? AppTheme.primaryColor
              : AppTheme.textTertiary,
          fontWeight: FontWeight.w700,
        ),
      ),
      style: TextButton.styleFrom(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing8),
        ),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );

    return Container(
      height: AppTheme.scale(context, 48),
      color: AppTheme.white,
      child: supportsSubFilter
          ? Row(
              children: [
                Expanded(
                  child: AppTabFilter<bool>(
                    bordered: false,
                    selected: excluirFinalizadas,
                    onChanged: onChanged,
                    options: [
                      (
                        true,
                        pendientesCount != null
                            ? 'Pendientes ($pendientesCount)'
                            : 'Pendientes',
                      ),
                      (
                        false,
                        todasCount != null ? 'Todas ($todasCount)' : 'Todas',
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  child: markAllButton,
                ),
              ],
            )
          : Center(child: markAllButton),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final NotificationModel item;
  final VoidCallback onTap;

  const _NotificationTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _buildIcon(item.type),
      title: Text(
        item.title,
        style: TextStyle(
          fontWeight: item.isRead ? FontWeight.w600 : FontWeight.bold,
          fontSize: AppTheme.scaleText(context, 14),
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _formatPriceInBody(item.body),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: AppTheme.scaleText(context, 13)),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          LiveTicker(
            builder: (context) => Text(
              _formatDate(item.createdAt),
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
      trailing: item.isRead
          ? null
          : Container(
              width: AppTheme.scale(context, 10),
              height: AppTheme.scale(context, 10),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.primaryColor,
              ),
            ),
      tileColor: item.isRead
          ? null
          : AppTheme.primaryColor.withValues(alpha: 0.04),
      onTap: onTap,
    );
  }

  Widget _buildIcon(NotificationType type) {
    switch (type) {
      case NotificationType.callIncoming:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.phoneCall,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.callMissed:
        return const CircleAvatar(
          backgroundColor: AppTheme.warningColor,
          child: Icon(
            LucideIcons.phoneMissed,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.callRejected:
        return const CircleAvatar(
          backgroundColor: AppTheme.errorColor,
          child: Icon(
            LucideIcons.phoneOff,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.callAccepted:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.phoneOutgoing,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.newOffer:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.shoppingBag,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.offerUpdated:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.notebookPen,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.offerRetracted:
        return const CircleAvatar(
          backgroundColor: AppTheme.warningColor,
          child: Icon(
            LucideIcons.mapPinOff,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.newRequest:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.clipboardPlus,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.requestUpdated:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.clipboardCheck,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.offerAccepted:
        return const CircleAvatar(
          backgroundColor: AppTheme.warningColor,
          child: Icon(
            LucideIcons.checkCircle,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.chatMessage:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.messageCircle,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.transactionValidated:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.star,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.transactionRejected:
        return const CircleAvatar(
          backgroundColor: AppTheme.errorColor,
          child: Icon(
            LucideIcons.receiptText,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.deliveryConfirmed:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.truck,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.deliveryStatusUpdated:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.refreshCw,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.deliveryConfirmationReminderClient:
        return const CircleAvatar(
          backgroundColor: AppTheme.warningColor,
          child: Icon(
            LucideIcons.alarmCheck,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.deliveryPreparationReminderProvider:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.package,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.newPaymentVoucher:
        return const CircleAvatar(
          backgroundColor: AppTheme.primaryColor,
          child: Icon(
            LucideIcons.dollarSign,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.lowRatingReceived:
        return const CircleAvatar(
          backgroundColor: AppTheme.errorColor,
          child: Icon(
            LucideIcons.starHalf,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.newLocalPaymentOrder:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.store,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.orderConfirmed:
        return const CircleAvatar(
          backgroundColor: AppTheme.secondaryColor,
          child: Icon(
            LucideIcons.checkCircle,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.paymentSubmitted:
        return const CircleAvatar(
          backgroundColor: AppTheme.primaryColor,
          child: Icon(
            LucideIcons.dollarSign,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
      case NotificationType.general:
        return const CircleAvatar(
          backgroundColor: AppTheme.infoColor,
          child: Icon(
            LucideIcons.bell,
            color: AppTheme.white,
            size: AppTheme.icon20,
          ),
        );
    }
  }

  String _formatPriceInBody(String body) {
    // Busca precios con 4 decimales y los formatea a 2
    final regex = RegExp(r'\$([0-9]+)\.([0-9]{4})');
    return body.replaceAllMapped(regex, (match) {
      final entero = match.group(1);
      final decimal = match.group(2);
      final valor = double.tryParse('$entero.$decimal') ?? 0.0;
      return '\$${valor.toStringAsFixed(2)}';
    });
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Ahora';
    if (diff.inHours < 1) return 'Hace ${diff.inMinutes} min';
    if (diff.inDays < 1) return 'Hace ${diff.inHours} h';
    if (diff.inDays < 7) return 'Hace ${diff.inDays} d';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}
