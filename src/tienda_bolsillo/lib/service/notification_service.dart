import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/notification_model.dart';
import 'package:tienda_bolsillo/service/app_badge_service.dart';

/// Categorías de filtro para la pantalla de notificaciones. [cliente] y
/// [proveedor] agrupan los tipos por destinatario real del push.
enum NotificationFilter { todas, llamadas, cliente, proveedor, chat }

extension NotificationFilterExt on NotificationFilter {
  String get label => switch (this) {
    NotificationFilter.todas => 'Todas',
    NotificationFilter.llamadas => 'Llamadas',
    NotificationFilter.cliente => 'Mis compras',
    NotificationFilter.proveedor => 'Mis ventas',
    NotificationFilter.chat => 'Chat',
  };

  List<String> get backendTypes => switch (this) {
    NotificationFilter.todas => [],
    NotificationFilter.llamadas => [
      'CALL_INCOMING',
      'CALL_MISSED',
      'CALL_REJECTED',
      'CALL_ACCEPTED',
    ],
    // Notificaciones que recibe el CLIENTE
    NotificationFilter.cliente => [
      'NEW_OFFER',
      'OFFER_UPDATED',
      'TRANSACTION_VALIDATED',
      'DELIVERY_STATUS_UPDATED',
      'DELIVERY_CONFIRMATION_REMINDER_CLIENT',
      'OFFER_WITHDRAWN_ACCOUNT_CLOSED',
    ],
    // Notificaciones que recibe el PROVEEDOR
    NotificationFilter.proveedor => [
      'NEW_REQUEST',
      'REQUEST_UPDATED',
      'OFFER_ACCEPTED',
      'OFFER_RETRACTED',
      'OFFER_CANCELLED_ACCOUNT_CLOSED',
      'DELIVERY_CONFIRMED',
      'DELIVERY_PREPARATION_REMINDER_PROVIDER',
      'NEW_PAYMENT_VOUCHER',
      'NEW_LOCAL_PAYMENT_ORDER',
    ],
    NotificationFilter.chat => ['CHAT_MESSAGE'],
  };
}

/// Servicio global de notificaciones (ChangeNotifierProvider en el root):
/// lista paginada, marcar leídas, inserción FCM en foreground y unreadCount.
class NotificationService extends ChangeNotifier {
  final http.Client _http = AuthenticatedHttpClient(http.Client());
  final String _baseUrl = '${ApiConfig.apiBaseUrl}/notifications';

  static const int _pageSize = 20;

  List<NotificationModel> _items = [];
  bool _loading = false;
  bool _isLoadingMore = false;
  int _currentPage = 1;
  int _totalPages = 1;
  int _totalUnreadCount = 0;
  NotificationFilter _activeFilter = NotificationFilter.todas;
  bool _deliveryClientRemindersEnabled = true;
  bool _deliveryProviderRemindersEnabled = true;
  bool _preferencesLoading = false;

  bool _excluirFinalizadas = false;

  // Totales para los chips "Pendientes"/"Todas" del sub-filtro (ver
  // supportsSubFilter). Se recalculan junto con fetchNotifications.
  int? _subFilterPendientesCount;
  int? _subFilterTodasCount;

  List<NotificationModel> get items => List.unmodifiable(_items);
  int get unreadCount => _totalUnreadCount;
  bool get loading => _loading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _currentPage < _totalPages;
  NotificationFilter get activeFilter => _activeFilter;
  bool get excluirFinalizadas => _excluirFinalizadas;
  int? get subFilterPendientesCount => _subFilterPendientesCount;
  int? get subFilterTodasCount => _subFilterTodasCount;

  bool get deliveryClientRemindersEnabled => _deliveryClientRemindersEnabled;
  bool get deliveryProviderRemindersEnabled =>
      _deliveryProviderRemindersEnabled;
  bool get preferencesLoading => _preferencesLoading;

  /// Solo los filtros por rol soportan el sub-filtro de pendientes.
  bool get supportsSubFilter =>
      _activeFilter == NotificationFilter.cliente ||
      _activeFilter == NotificationFilter.proveedor;

  void loadFilterPreference({
    NotificationFilter defaultFilter = NotificationFilter.todas,
  }) {
    _activeFilter = defaultFilter;
    // Para los filtros por rol arrancar con "Pendientes" por defecto
    _excluirFinalizadas =
        defaultFilter == NotificationFilter.cliente ||
        defaultFilter == NotificationFilter.proveedor;
    notifyListeners();
  }

  Future<void> setFilter(NotificationFilter filter) async {
    if (_activeFilter == filter) return;
    _activeFilter = filter;
    _excluirFinalizadas =
        filter == NotificationFilter.cliente ||
        filter == NotificationFilter.proveedor;
    notifyListeners();
    await fetchNotifications();
  }

  /// Limpia todo el estado en memoria antes de [loadFilterPreference] para
  /// evitar que datos de una sesión anterior persistan al cambiar de cuenta.
  void reset() {
    _items = [];
    _loading = false;
    _isLoadingMore = false;
    _currentPage = 1;
    _totalPages = 1;
    _totalUnreadCount = 0;
    _activeFilter = NotificationFilter.todas;
    _excluirFinalizadas = false;
    _subFilterPendientesCount = null;
    _subFilterTodasCount = null;
    unawaited(AppBadgeService.clear());
    notifyListeners();
  }

  Future<void> setExcluirFinalizadas(bool value) async {
    if (_excluirFinalizadas == value) return;
    _excluirFinalizadas = value;
    notifyListeners();
    await fetchNotifications();
  }

  void addLocalNotification({
    required String title,
    required String body,
    required String type,
    Map<String, dynamic>? data,
    String? targetRoute,
  }) {
    // ID negativo para distinguir notificaciones locales de las de BD
    final n = NotificationModel(
      id: -DateTime.now().millisecondsSinceEpoch,
      title: title,
      body: body,
      type: NotificationModel.parseType(type),
      data: data,
      targetRoute: targetRoute,
      isRead: false,
      createdAt: DateTime.now(),
    );
    _items = [n, ..._items];
    _totalUnreadCount++;
    unawaited(AppBadgeService.setCount(_totalUnreadCount));
    notifyListeners();
  }

  Future<void> fetchUnreadCount() async {
    try {
      final response = await _http.get(Uri.parse('$_baseUrl/unread-count'));
      if (response.statusCode == 200) {
        final body = json.decode(response.body) as Map<String, dynamic>;
        _totalUnreadCount = (body['unread_count'] as int?) ?? 0;
        // Fuente de verdad del backend -- pisa cualquier conteo aproximado
        // que haya dejado el isolate de background.
        unawaited(AppBadgeService.setCount(_totalUnreadCount));
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> fetchReminderPreferences() async {
    _preferencesLoading = true;
    notifyListeners();
    try {
      final response = await _http.get(Uri.parse('$_baseUrl/preferences'));
      if (response.statusCode == 200) {
        final body = json.decode(response.body) as Map<String, dynamic>;
        _deliveryClientRemindersEnabled =
            body['recordatorios_cliente_activos'] as bool? ?? true;
        _deliveryProviderRemindersEnabled =
            body['recordatorios_proveedor_activos'] as bool? ?? true;
      }
    } catch (_) {
      // Silencioso para no bloquear UX.
    } finally {
      _preferencesLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateReminderPreferences({
    bool? clientEnabled,
    bool? providerEnabled,
  }) async {
    final previousClient = _deliveryClientRemindersEnabled;
    final previousProvider = _deliveryProviderRemindersEnabled;

    if (clientEnabled != null) {
      _deliveryClientRemindersEnabled = clientEnabled;
    }
    if (providerEnabled != null) {
      _deliveryProviderRemindersEnabled = providerEnabled;
    }
    _preferencesLoading = true;
    notifyListeners();

    final payload = <String, dynamic>{
      if (clientEnabled != null) 'recordatorios_cliente_activos': clientEnabled,
      if (providerEnabled != null)
        'recordatorios_proveedor_activos': providerEnabled,
    };

    try {
      final response = await _http.patch(
        Uri.parse('$_baseUrl/preferences'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );
      if (response.statusCode == 200) {
        final body = json.decode(response.body) as Map<String, dynamic>;
        _deliveryClientRemindersEnabled =
            body['recordatorios_cliente_activos'] as bool? ??
            _deliveryClientRemindersEnabled;
        _deliveryProviderRemindersEnabled =
            body['recordatorios_proveedor_activos'] as bool? ??
            _deliveryProviderRemindersEnabled;
      } else {
        _deliveryClientRemindersEnabled = previousClient;
        _deliveryProviderRemindersEnabled = previousProvider;
      }
    } catch (_) {
      // Revertimos si falla para no dejar UI desincronizada.
      _deliveryClientRemindersEnabled = previousClient;
      _deliveryProviderRemindersEnabled = previousProvider;
    } finally {
      _preferencesLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchNotifications({bool loadMore = false}) async {
    if (loadMore) {
      if (_isLoadingMore || !hasMore) return;
      _isLoadingMore = true;
      notifyListeners();
    } else {
      _loading = true;
      _currentPage = 1;
      notifyListeners();
    }

    try {
      final page = loadMore ? _currentPage + 1 : 1;
      final types = _activeFilter.backendTypes;

      final base = Uri.parse(_baseUrl);
      final uri = Uri(
        scheme: base.scheme,
        host: base.host,
        port: base.port,
        path: base.path,
        queryParameters: <String, dynamic>{
          'page': '$page',
          'limit': '$_pageSize',
          if (types.isNotEmpty) 'types': types,
          if (_excluirFinalizadas && supportsSubFilter)
            'excluir_finalizadas': 'true',
        },
      );
      final response = await _http.get(uri);
      if (response.statusCode == 200) {
        final body = json.decode(response.body) as Map<String, dynamic>;
        final list = body['items'] as List;
        final parsed = list
            .map((j) => NotificationModel.fromJson(j as Map<String, dynamic>))
            .toList();

        _totalPages = body['total_pages'] as int? ?? 1;
        _currentPage = page;

        if (loadMore) {
          _items = [..._items, ...parsed];
        } else {
          _items = parsed;
        }

        // Refrescar el contador real solo en la carga inicial
        if (!loadMore) {
          fetchUnreadCount();
          if (supportsSubFilter) _loadSubFilterCounts(types);
        }
      }
    } catch (_) {
      // Silencioso — la lista queda con datos previos
    } finally {
      _loading = false;
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  Uri _buildListUri({
    required List<String> types,
    required bool excluirFinalizadas,
  }) {
    final base = Uri.parse(_baseUrl);
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.port,
      path: base.path,
      queryParameters: <String, dynamic>{
        'page': '1',
        'limit': '1',
        if (types.isNotEmpty) 'types': types,
        if (excluirFinalizadas) 'excluir_finalizadas': 'true',
      },
    );
  }

  // Totales para los chips "Pendientes"/"Todas", acotados al rol activo.
  // Se piden con limit: 1 porque solo interesa el total paginado.
  Future<void> _loadSubFilterCounts(List<String> types) async {
    try {
      final responses = await Future.wait([
        _http.get(_buildListUri(types: types, excluirFinalizadas: true)),
        _http.get(_buildListUri(types: types, excluirFinalizadas: false)),
      ]);
      if (responses.any((r) => r.statusCode != 200)) return;
      final pendientesBody =
          json.decode(responses[0].body) as Map<String, dynamic>;
      final todasBody = json.decode(responses[1].body) as Map<String, dynamic>;
      _subFilterPendientesCount = pendientesBody['total'] as int? ?? 0;
      _subFilterTodasCount = todasBody['total'] as int? ?? 0;
      notifyListeners();
    } catch (_) {
      // Si falla, los chips simplemente se quedan sin número.
    }
  }

  Future<void> markRead(int id) async {
    final wasUnread = _items.any((n) => n.id == id && !n.isRead);
    // Actualización optimista
    _items = _items
        .map((n) => n.id == id ? n.copyWith(isRead: true) : n)
        .toList();
    if (wasUnread && _totalUnreadCount > 0) _totalUnreadCount--;
    unawaited(AppBadgeService.setCount(_totalUnreadCount));
    notifyListeners();
    if (id < 0) return; // local-only, sin persistencia en backend
    try {
      final response = await _http.patch(Uri.parse('$_baseUrl/$id/read'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
    } catch (_) {
      // El backend no confirmó el cambio: revertir para no dejar el badge
      // desincronizado hasta el próximo fetchNotifications() completo.
      if (wasUnread) {
        _items = _items
            .map((n) => n.id == id ? n.copyWith(isRead: false) : n)
            .toList();
        _totalUnreadCount++;
        unawaited(AppBadgeService.setCount(_totalUnreadCount));
        notifyListeners();
      }
    }
  }

  Future<void> markAllRead() async {
    final previousItems = _items;
    final previousUnreadCount = _totalUnreadCount;
    _items = _items.map((n) => n.copyWith(isRead: true)).toList();
    _totalUnreadCount = 0;
    unawaited(AppBadgeService.clear());
    notifyListeners();
    try {
      final response = await _http.patch(Uri.parse('$_baseUrl/read-all'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
    } catch (_) {
      _items = previousItems;
      _totalUnreadCount = previousUnreadCount;
      unawaited(AppBadgeService.setCount(_totalUnreadCount));
      notifyListeners();
    }
  }
}
