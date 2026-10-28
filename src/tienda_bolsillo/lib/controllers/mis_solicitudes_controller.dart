import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

enum SolicitudFilter {
  todas,
  activas,
  aceptadas,
  cerradas,
  canceladas,
  expiradas,
}

class MisSolicitudesController extends ChangeNotifier {
  final SolicitudService _solicitudService;
  bool _isDisposed = false;

  int _currentPage = 1;
  final int _pageSize = 5; // Cambiado a 5 para lazy loading
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;
  PaginatedSolicitudesResponse? _currentResponse;

  final List<SolicitudListItem> _allItems = [];
  int _totalPages = 0;

  int _requestGeneration = 0;

  late SolicitudFilter _selectedFilter;
  String _searchQuery = '';

  final Map<SolicitudFilter, int> _filterCounts = {};

  MisSolicitudesController({
    required SolicitudService solicitudService,
    SolicitudFilter? initialFilter,
  }) : _solicitudService = solicitudService,
       _selectedFilter = initialFilter ?? SolicitudFilter.todas;

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  SolicitudService get solicitudService => _solicitudService;

  int get currentPage => _currentPage;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  String? get errorMessage => _errorMessage;
  PaginatedSolicitudesResponse? get currentResponse => _currentResponse;
  bool get hasItems => filteredItems.isNotEmpty;
  bool get hasNextPage => _currentPage < _totalPages;
  bool get hasPreviousPage => _currentPage > 1;
  SolicitudFilter get selectedFilter => _selectedFilter;
  Map<SolicitudFilter, int> get filterCounts => Map.unmodifiable(_filterCounts);
  String get searchQuery => _searchQuery;
  List<SolicitudListItem> get allItems => List.unmodifiable(_allItems);

  List<SolicitudListItem> get filteredItems {
    if (_searchQuery.isEmpty) return List.unmodifiable(_allItems);
    final query = _searchQuery.toLowerCase();
    return _allItems
        .where(
          (item) =>
              item.titulo.toLowerCase().contains(query) ||
              item.descripcion.toLowerCase().contains(query),
        )
        .toList();
  }

  List<String>? _estadosBackend() => _estadosBackendFor(_selectedFilter);

  static List<String>? _estadosBackendFor(SolicitudFilter filter) =>
      switch (filter) {
        SolicitudFilter.todas => null,
        SolicitudFilter.activas => [EstadoSolicitudEnum.activo.value],
        SolicitudFilter.aceptadas => [EstadoSolicitudEnum.aceptada.value],
        SolicitudFilter.cerradas => [EstadoSolicitudEnum.cerrado.value],
        SolicitudFilter.canceladas => [EstadoSolicitudEnum.cancelada.value],
        SolicitudFilter.expiradas => [EstadoSolicitudEnum.expirada.value],
      };

  Future<void> loadFilterCounts() async {
    try {
      final results = await Future.wait(
        SolicitudFilter.values.map(
          (f) => _solicitudService.getMyRequests(
            page: 1,
            limit: 1,
            estados: _estadosBackendFor(f),
          ),
        ),
      );
      _filterCounts
        ..clear()
        ..addEntries(
          SolicitudFilter.values.indexed.map(
            (e) => MapEntry(e.$2, results[e.$1].total),
          ),
        );
      _safeNotify();
    } catch (_) {}
  }

  void setFilter(SolicitudFilter filter) {
    if (_selectedFilter == filter) return;
    _selectedFilter = filter;
    resetPagination();
    loadSolicitudes();
  }

  void setSearchQuery(String query) {
    if (_searchQuery != query) {
      _searchQuery = query;
      _safeNotify();
    }
  }

  /// Carga las solicitudes (inicial o paginación).
  ///
  /// `silent`: refresco de fondo con datos ya en pantalla -- no toca
  /// `_isLoading`/`_allItems`/`_errorMessage` hasta que la respuesta llega,
  /// para no parpadear la lista ya visible.
  Future<void> loadSolicitudes({
    bool loadMore = false,
    bool silent = false,
  }) async {
    if (loadMore) {
      if (_isLoadingMore || !hasNextPage) return;
      _isLoadingMore = true;
      _currentPage++;
    } else {
      if (_isLoading) return;
      _currentPage = 1;
      _requestGeneration++;
      if (!silent) {
        _isLoading = true;
        _allItems.clear();
      }
    }
    final requestGeneration = _requestGeneration;

    if (!silent) _errorMessage = null;
    _safeNotify();

    try {
      final response = await _solicitudService.getMyRequests(
        page: _currentPage,
        limit: _pageSize,
        estados: _estadosBackend(),
      );

      if (requestGeneration != _requestGeneration) return;

      _currentResponse = response;
      if (loadMore) {
        _allItems.addAll(response.items);
      } else {
        _allItems
          ..clear()
          ..addAll(response.items);
      }
      _totalPages = response.totalPages;

      if (!loadMore) unawaited(loadFilterCounts());

      if (loadMore) {
        _isLoadingMore = false;
      } else {
        _isLoading = false;
      }
      _safeNotify();
    } on SolicitudException catch (e) {
      if (requestGeneration != _requestGeneration) return;
      if (!loadMore && silent) return;
      _errorMessage = e.message;
      if (loadMore) {
        _isLoadingMore = false;
        _currentPage--;
      } else {
        _isLoading = false;
      }
      _safeNotify();
    } catch (e) {
      if (requestGeneration != _requestGeneration) return;
      if (!loadMore && silent) return;
      _errorMessage = AppErrorMessages.fromException(e);
      if (loadMore) {
        _isLoadingMore = false;
        _currentPage--;
      } else {
        _isLoading = false;
      }
      _safeNotify();
    }
  }

  Future<void> loadMore() async {
    // `_isLoading` (no solo `_isLoadingMore`): sin este chequeo, un
    // loadMore() disparado mientras una recarga completa seguía en vuelo
    // corría en paralelo. Si la página 2 llegaba primero, `_currentPage`
    // avanzaba a 2 sobre datos que la recarga completa (página 1) iba a
    // pisar un instante después (`_allItems..clear()..addAll(page1)`) --
    // dejando la lista en `_currentPage=2` con los ítems de la página 2
    // nunca mergeados, y el próximo loadMore() saltándose esa página para
    // siempre.
    if (!hasNextPage || _isLoadingMore || _isLoading) return;
    await loadSolicitudes(loadMore: true);
  }

  void resetPagination() {
    _requestGeneration++;
    _currentPage = 1;
    _allItems.clear();
    _currentResponse = null;
    _errorMessage = null;
    _totalPages = 0;

    _isLoadingMore = false;
    _safeNotify();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _solicitudService.dispose();
    super.dispose();
  }
}
