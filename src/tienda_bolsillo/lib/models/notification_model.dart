/// Modelo de notificación fcm para los eventos de pide, oferta, cobra, paga, entrega y recibe
enum NotificationType {
  callIncoming,
  callMissed,
  callRejected,
  callAccepted,
  newOffer,
  offerUpdated,
  offerRetracted,
  newRequest,
  requestUpdated,
  offerAccepted,
  chatMessage,
  transactionValidated,
  transactionRejected,
  deliveryConfirmed,
  deliveryStatusUpdated,
  deliveryConfirmationReminderClient,
  deliveryPreparationReminderProvider,
  newPaymentVoucher,
  newLocalPaymentOrder,
  orderConfirmed,
  paymentSubmitted,
  lowRatingReceived,
  general,
}

class NotificationModel {
  final int id;
  final String title;
  final String body;
  final NotificationType type;
  final Map<String, dynamic>? data;
  final String? targetRoute;
  final bool isRead;
  final DateTime createdAt;

  const NotificationModel({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    this.data,
    this.targetRoute,
    required this.isRead,
    required this.createdAt,
  });

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    return NotificationModel(
      id: json['id'] as int,
      title: json['title'] as String,
      body: json['body'] as String,
      type: parseType(json['type'] as String? ?? 'GENERAL'),
      data: json['data'] != null
          ? Map<String, dynamic>.from(json['data'] as Map)
          : null,
      targetRoute: json['target_route'] as String?,
      isRead: json['is_read'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  NotificationModel copyWith({bool? isRead}) => NotificationModel(
    id: id,
    title: title,
    body: body,
    type: type,
    data: data,
    targetRoute: targetRoute,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );

  static NotificationType parseType(String raw) {
    switch (raw) {
      case 'CALL_INCOMING':
        return NotificationType.callIncoming;
      case 'CALL_MISSED':
        return NotificationType.callMissed;
      case 'CALL_REJECTED':
        return NotificationType.callRejected;
      case 'CALL_ACCEPTED':
        return NotificationType.callAccepted;
      case 'NEW_OFFER':
        return NotificationType.newOffer;
      case 'OFFER_UPDATED':
        return NotificationType.offerUpdated;
      case 'OFFER_RETRACTED':
        return NotificationType.offerRetracted;
      case 'NEW_REQUEST':
        return NotificationType.newRequest;
      case 'REQUEST_UPDATED':
        return NotificationType.requestUpdated;
      case 'OFFER_ACCEPTED':
        return NotificationType.offerAccepted;
      case 'CHAT_MESSAGE':
        return NotificationType.chatMessage;
      case 'TRANSACTION_VALIDATED':
        return NotificationType.transactionValidated;
      case 'TRANSACTION_REJECTED':
        return NotificationType.transactionRejected;
      case 'DELIVERY_CONFIRMED':
        return NotificationType.deliveryConfirmed;
      case 'DELIVERY_STATUS_UPDATED':
        return NotificationType.deliveryStatusUpdated;
      case 'DELIVERY_CONFIRMATION_REMINDER_CLIENT':
        return NotificationType.deliveryConfirmationReminderClient;
      case 'DELIVERY_PREPARATION_REMINDER_PROVIDER':
        return NotificationType.deliveryPreparationReminderProvider;
      case 'NEW_PAYMENT_VOUCHER':
        return NotificationType.newPaymentVoucher;
      case 'NEW_LOCAL_PAYMENT_ORDER':
        return NotificationType.newLocalPaymentOrder;
      case 'ORDER_CONFIRMED':
        return NotificationType.orderConfirmed;
      case 'PAYMENT_SUBMITTED':
        return NotificationType.paymentSubmitted;
      case 'LOW_RATING_RECEIVED':
        return NotificationType.lowRatingReceived;
      default:
        return NotificationType.general;
    }
  }
}
