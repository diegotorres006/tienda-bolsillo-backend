import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/entrega_detalle_seed.dart';
import 'package:tienda_bolsillo/models/entrega_list_model.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/screens/calificacion_screen.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/entrega_service.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/utils/delivery_status_flow.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/app_tab_filter.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/motivo_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/pill_action_effect.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/widgets/responsive_photo_stack.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _ComboPago {
  domicilio('A  Domicilio'),
  local('En Local');

  final String label;
  const _ComboPago(this.label);
}

String _entregaDistintivo(EntregaListItem item) =>
    pedidoDistintivo(id: item.transaccionId, titulo: item.titulo);

class EntregasScreen extends StatefulWidget {
  final DeliveryStatus? historialEstado;
  final String? historialTitulo;

  final String screenTitle;

  const EntregasScreen({
    super.key,
    this.historialEstado,
    this.historialTitulo,
    this.screenTitle = 'Entregas',
  });

  @override
  State<EntregasScreen> createState() => _EntregasScreenState();
}

class _EntregasScreenState extends State<EntregasScreen> {
  final _entregaService = EntregaService();
  final _transaccionService = TransaccionService();
  final _session = SessionService();
  final _scrollController = ScrollController();

  final Set<int> _processingQuickAction = {};

  List<EntregaListItem> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _page = 1;
  bool _hasMore = true;

  static const int _activasLimit = 100;
  List<EntregaListItem> _activas = [];
  int _activasTotal = 0;
  bool _loadingActivas = true;
  String? _errorActivas;
  _ComboPago? _comboFiltro;

  // `sortAt` del pedido más reciente visto — permite distinguir "llegó algo
  // nuevo" de "se refrescó la lista pero no cambió nada".
  DateTime? _masRecienteVistoAt;

  static const int _pageSize = 20;

  bool get _isProveedor => _session.isProveedor;

  // Estado del historial que se está viendo — estado local, se cambia con
  // el filtro visible sin salir de la pestaña.
  DeliveryStatus? _historialEstado;

  bool get _isHistorial => _historialEstado != null;

  bool get _pushedComoHistorial => widget.historialEstado != null;

  // "En curso" muestra solo entregas pendientes de validar vía
  // `solo_activas`; los historiales piden un estado puntual, no activas.
  String? get _estadoEntregaFiltro => _historialEstado?.toDatabaseValue;

  // Refresco automático ante eventos FCM de entrega (ver EntregasRefreshSignal).
  EntregasRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _historialEstado = widget.historialEstado;
    _scrollController.addListener(_onScroll);
    _loadActivasOEntregas();
    _refreshSignal = context.read<EntregasRefreshSignal>();
    _refreshSignal!.addListener(_onEntregaEvent);
  }

  void _loadActivasOEntregas({bool silent = false}) {
    if (!_isHistorial && _isProveedor) {
      _loadActivasProveedor(silent: silent);
    } else {
      _loadEntregas(silent: silent);
    }
  }

  /// Coalesce ráfagas de eventos FCM cercanos en un solo refresh.
  void _onEntregaEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final silent = (!_isHistorial && _isProveedor)
          ? _activas.isNotEmpty
          : _items.isNotEmpty;
      _loadActivasOEntregas(silent: silent);
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _entregaService.dispose();
    _transaccionService.dispose();
    _refreshSignal?.removeListener(_onEntregaEvent);
    _refreshDebounce?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || !_hasMore || _loading) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  Future<void> _loadActivasProveedor({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loadingActivas = true;
        _errorActivas = null;
      });
    }

    try {
      final result = await _entregaService.getMisEntregas(
        actor: EntregaActor.proveedor,
        page: 1,
        limit: _activasLimit,
        soloActivas: true,
      );
      if (!mounted) return;
      setState(() {
        _activas = result.items;
        _activasTotal = result.total;
        _loadingActivas = false;
        _ensureComboFiltroSelected();
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _errorActivas = AppErrorMessages.fromException(e);
        _loadingActivas = false;
      });
    }
  }

  /// Sin tab "Todas", siempre debe quedar un combo real seleccionado: si
  /// llegó un pedido más nuevo de otro tipo, salta a su filtro.
  void _ensureComboFiltroSelected() {
    if (_activas.isNotEmpty) {
      final masReciente = _activas.first;
      final masRecienteAt = masReciente.sortAt;
      if (masRecienteAt != null) {
        final esNuevo =
            _masRecienteVistoAt == null ||
            masRecienteAt.isAfter(_masRecienteVistoAt!);
        _masRecienteVistoAt = masRecienteAt;
        if (esNuevo) {
          _comboFiltro = _classify(masReciente);
          return;
        }
      }
    }

    final grupos = _agruparActivas();
    if (_comboFiltro != null && grupos[_comboFiltro]!.isNotEmpty) return;
    final conDatos = _ComboPago.values.where((c) => grupos[c]!.isNotEmpty);
    _comboFiltro = conDatos.isNotEmpty ? conDatos.first : _ComboPago.local;
  }

  Future<void> _loadEntregas({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _hasMore = true;
      });
    }

    try {
      final result = await _entregaService.getMisEntregas(
        actor: _isProveedor ? EntregaActor.proveedor : EntregaActor.cliente,
        page: 1,
        limit: _pageSize,
        estadoEntrega: _estadoEntregaFiltro,
        soloActivas: !_isHistorial,
      );

      if (!mounted) return;
      setState(() {
        _items = result.items;
        _page = 1;
        _hasMore = result.page < result.totalPages;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = AppErrorMessages.fromException(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (!mounted || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);

    try {
      final nextPage = _page + 1;
      final result = await _entregaService.getMisEntregas(
        actor: _isProveedor ? EntregaActor.proveedor : EntregaActor.cliente,
        page: nextPage,
        limit: _pageSize,
        estadoEntrega: _estadoEntregaFiltro,
        soloActivas: !_isHistorial,
      );

      if (!mounted) return;
      setState(() {
        _items = [..._items, ...result.items];
        _page = nextPage;
        _hasMore = result.page < result.totalPages;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _openDetalle(EntregaListItem item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EntregaDetalleScreen(
          transaccionId: item.transaccionId,
          seed: EntregaDetalleSeed(
            transaccionId: item.transaccionId,
            titulo: item.titulo,
            counterpartName: item.counterpart.nombre,
          ),
        ),
      ),
    );
    if (!_isHistorial && _isProveedor) {
      _loadActivasProveedor();
    } else {
      _loadEntregas();
    }
  }

  DeliveryStatus? _unambiguousNextStatus(EntregaListDeliveryInfo entrega) {
    final available = DeliveryStatusFlow.availableProviderStatuses(
      entrega.deliveryType,
      entrega.estadoEntrega,
    );
    return available.length == 1 ? available.first : null;
  }

  Future<void> _handleQuickAction(
    EntregaListItem item,
    DeliveryStatus target,
  ) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: DeliveryStatusFlow.quickActionLabel(target),
      message:
          '¿Confirmas que "${_entregaDistintivo(item)}" pasa a '
          '"${DeliveryStatusFlow.statusLabel(target, item.delivery.deliveryType)}"?',
      confirmLabel: 'Confirmar',
      cancelLabel: 'Cancelar',
    );
    if (confirmed != true || !mounted) return;

    setState(() => _processingQuickAction.add(item.entregaId));
    try {
      await _transaccionService.actualizarEntregaEstado(
        item.transaccionId,
        EntregaEstadoUpdateRequest(estado: target),
      );
      if (!mounted) return;
      // Actualizar en el sitio en vez de recargar: evita competir con el
      // reload debounced de notify() y un pantallazo de loading innecesario.
      final now = DateTime.now();
      final idx = _activas.indexWhere((i) => i.entregaId == item.entregaId);
      if (idx != -1) {
        setState(() {
          _activas[idx] = _activas[idx].copyWith(
            delivery: _activas[idx].delivery.copyWith(estadoEntrega: target),
            sortAt: now,
            updatedAt: now,
          );
        });
      }
      context.read<EntregasRefreshSignal>().notify();
    } catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, AppErrorMessages.fromException(e));
    } finally {
      if (mounted) {
        setState(() => _processingQuickAction.remove(item.entregaId));
      }
    }
  }

  /// El proveedor cierra la entrega con el código del cliente directo desde
  /// la tarjeta, sin obligarlo a entrar al detalle primero.
  Future<void> _handleRegistrarEntregaDesdeCard(EntregaListItem item) async {
    final codigo = await showMotivoSheet(
      context,
      title: 'Registrar la entrega',
      message:
          'Pídele al cliente el código que aparece en su app y escríbelo aquí. '
          'Con el código, el pedido se cerrará automáticamente si el cliente '
          'no reporta un problema.',
      actionLabel: 'Confirmar entrega',
      actionColor: AppTheme.secondaryColor,
      campoLabel: 'Código del cliente',
      campoIcono: LucideIcons.qrCode,
      maxLines: 1,
      keyboardType: TextInputType.number,
      maxLength: 6,
      secondaryLabel: 'No pude obtener el código',
    );
    if (!mounted) return;

    if (codigo == null) {
      // Eligió la ruta sin código: queda como declaración suya y el pedido
      // no se cerrará solo, así que se le pide explicar qué pasó.
      await _handleRegistrarSinCodigoDesdeCard(item);
      return;
    }
    if (codigo.isEmpty) return;

    await _registrarEntregaDesdeCard(item, codigo: codigo);
  }

  Future<void> _handleRegistrarSinCodigoDesdeCard(EntregaListItem item) async {
    final motivo = await showMotivoSheet(
      context,
      title: 'Entrega sin código',
      message:
          'Cuéntanos por qué no pudiste obtener el código. El pedido quedará '
          'entregado, pero no se cerrará solo: hará falta que el cliente lo '
          'confirme.',
      actionLabel: 'Registrar sin código',
      actionColor: AppTheme.warningColor,
      campoLabel: 'Qué pasó',
    );
    if (motivo == null || !mounted) return;
    if (motivo.isEmpty) {
      AppTheme.showErrorToast(
        context,
        'Necesitamos que expliques por qué no pudiste obtener el código.',
      );
      return;
    }

    await _registrarEntregaDesdeCard(item, observaciones: motivo);
  }

  Future<void> _registrarEntregaDesdeCard(
    EntregaListItem item, {
    String? codigo,
    String? observaciones,
  }) async {
    setState(() => _processingQuickAction.add(item.entregaId));
    try {
      await _transaccionService.registrarEntrega(
        item.transaccionId,
        codigoConfirmacion: codigo,
        observaciones: observaciones,
      );
      if (!mounted) return;
      // Mismo criterio que _handleQuickAction: actualizar en el sitio en vez
      // de recargar, para no competir con el reload debounced de notify().
      final now = DateTime.now();
      final idx = _activas.indexWhere((i) => i.entregaId == item.entregaId);
      if (idx != -1) {
        setState(() {
          _activas[idx] = _activas[idx].copyWith(
            delivery: _activas[idx].delivery.copyWith(
              estadoEntrega: DeliveryStatus.delivered,
            ),
            sortAt: now,
            updatedAt: now,
          );
        });
      }
      context.read<EntregasRefreshSignal>().notify();
      AppTheme.showSuccessToast(
        context,
        codigo != null
            ? 'Entrega registrada. El pedido se cerrará automáticamente si '
                  'el cliente no reporta un problema.'
            : 'Entrega registrada. Le avisamos al cliente para que la confirme.',
      );
    } catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, AppErrorMessages.fromException(e));
    } finally {
      if (mounted) {
        setState(() => _processingQuickAction.remove(item.entregaId));
      }
    }
  }

  bool _clientCanConfirm(EntregaListItem item) {
    return item.payment.estado == EstadoTransaccion.validada &&
        (item.delivery.estadoEntrega == DeliveryStatus.readyForPickup ||
            item.delivery.estadoEntrega == DeliveryStatus.inTransit);
  }

  // Umbral desde el que se ofrece al cliente escalar directo con el
  // negocio; ajustable, no hay SLA formal detrás todavía.
  static const _stalledThreshold = Duration(hours: 2);

  bool _isStalled(EntregaListItem item) {
    final status = item.delivery.estadoEntrega;
    if (status == DeliveryStatus.completed ||
        status == DeliveryStatus.cancelled) {
      return false;
    }
    final reference = item.updatedAt;
    if (reference == null) return false;
    return DateTime.now().difference(reference) >= _stalledThreshold;
  }

  Future<void> _openChatFor(int ofertaId, int proveedorId) async {
    try {
      final chatService = context.read<ChatService>();
      final conv = await chatService.getOrCreateConversacion(
        ofertaId: ofertaId,
        proveedorId: proveedorId,
      );
      if (!mounted) return;
      if (conv != null) {
        navigatorKey.currentState!.push(
          MaterialPageRoute(
            builder: (_) => ConversacionScreen(conversacion: conv),
          ),
        );
      } else {
        AppDialog.blocked(
          context,
          title: 'Chat no disponible',
          message: 'No se pudo abrir el chat con este negocio.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error de chat',
          message: 'Error al abrir el chat. Intenta de nuevo.',
        );
      }
    }
  }

  Future<void> _handleClientQuickAction(EntregaListItem item) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '¿Recibiste tu pedido?',
      message: '"${_entregaDistintivo(item)}"',
      confirmLabel: 'Sí',
      cancelLabel: 'Aún no',
      icon: LucideIcons.checkCircle,
      confirmColor: AppTheme.successColor,
    );
    if (!mounted) return;
    if (!confirmed) {
      // "Aún no" abre el chat para que el cliente le pregunte al proveedor
      // el motivo de la demora, en vez de simplemente cerrar el diálogo.
      if (item.ordenId != null) {
        await _openChatFor(item.ordenId!, item.counterpart.id);
      }
      return;
    }

    setState(() => _processingQuickAction.add(item.entregaId));
    try {
      await _transaccionService.confirmarEntrega(item.transaccionId);
      if (!mounted) return;
      // Optimista: actualiza en el sitio en vez de esperar el reload. Ya no
      // se quita de la lista: el backend sigue mostrándola hasta calificar.
      final idx = _items.indexWhere((i) => i.entregaId == item.entregaId);
      if (idx != -1) {
        setState(() {
          _items[idx] = _items[idx].copyWith(
            delivery: _items[idx].delivery.copyWith(
              estadoEntrega: DeliveryStatus.completed,
            ),
          );
        });
      }
      context.read<EntregasRefreshSignal>().notify();
      _showCompletionSheet(item);
      unawaited(_loadEntregas());
    } catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, AppErrorMessages.fromException(e));
    } finally {
      if (mounted) {
        setState(() => _processingQuickAction.remove(item.entregaId));
      }
    }
  }

  // Hoja de cierre tras confirmar recepción — mismo patrón que
  // entrega_detalle_screen.dart para que ambas vías se comporten igual.
  void _showCompletionSheet(EntregaListItem item) {
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppBottomSheet(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing24),
            0,
            AppTheme.scale(context, AppTheme.spacing24),
            AppTheme.scale(context, AppTheme.spacing24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: AppTheme.scale(
                  context,
                  AppTheme.dialogLargeIconCircleSize,
                ),
                height: AppTheme.scale(
                  context,
                  AppTheme.dialogLargeIconCircleSize,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.successColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.checkCircle,
                  size: AppTheme.icon40,
                  color: AppTheme.successColor,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
              Text(
                'Pedido completado',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 20),
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              Text(
                'Tu pedido fue recibido. Cuéntanos tu experiencia.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.overlayStrong,
                  height: 1.4,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing12),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppTheme.radius10),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.user,
                          size: AppTheme.icon15,
                          color: AppTheme.textSecondary,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        Text(
                          'Negocio: ',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 13),
                            color: AppTheme.textTertiary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            item.counterpart.nombre,
                            style: AppTheme.labelSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.shoppingBag,
                          size: AppTheme.icon15,
                          color: AppTheme.textSecondary,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        Expanded(
                          child: Text(
                            _entregaDistintivo(item),
                            style: AppTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textSecondary,
                        side: const BorderSide(color: AppTheme.border),
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.borderRadiusLarge,
                          ),
                        ),
                        textStyle: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: AppTheme.scaleText(context, 15),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Después'),
                    ),
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
                  Expanded(
                    child: CustomButton(
                      text: 'Calificar ahora',
                      onPressed: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CalificacionScreen(
                              transaccionId: item.transaccionId,
                              tituloSolicitud: item.titulo,
                              nombreContraparte: item.counterpart.nombre,
                              montoTotal: item.payment.montoTotal,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final esHomeProveedor = !_isHistorial && _isProveedor;
    // A Domicilio/En Local es el filtro más usado del proveedor: queda
    // siempre visible en vez de esconderse en el menú ⋮.
    final mostrarComboBar =
        esHomeProveedor &&
        !_loadingActivas &&
        _errorActivas == null &&
        _activas.isNotEmpty;
    return AppScaffold(
      title: widget.historialTitulo ?? widget.screenTitle,
      backgroundColor: AppTheme.surfaceSubtle,
      filters: mostrarComboBar ? _buildComboFilterBar() : null,
      // El historial se activa como filtro en el sitio sin Navigator.push,
      // así que AppScaffold no muestra el botón de volver automático.
      leading: (_isHistorial && !_pushedComoHistorial)
          ? IconButton(
              icon: const Icon(LucideIcons.chevronLeft),
              tooltip: 'Volver',
              onPressed: () {
                setState(() => _historialEstado = null);
                _loadActivasOEntregas();
              },
            )
          : null,
      // Solo en la tab raíz: el push de historial ya lleva su propio título
      // fijo y no tiene filtros para cambiarlo.
      actions: _pushedComoHistorial
          ? null
          : [
              AppFilterButton(
                active: _historialEstado != null,
                groups: [_estadoFilterOptions()],
              ),
            ],
      body: esHomeProveedor ? _buildProveedorHomeBody() : _buildBody(),
    );
  }

  _ComboPago _classify(EntregaListItem item) {
    return item.delivery.deliveryType == DeliveryType.delivery
        ? _ComboPago.domicilio
        : _ComboPago.local;
  }

  Map<_ComboPago, List<EntregaListItem>> _agruparActivas() {
    final grupos = <_ComboPago, List<EntregaListItem>>{
      for (final c in _ComboPago.values) c: [],
    };
    for (final item in _activas) {
      grupos[_classify(item)]!.add(item);
    }
    return grupos;
  }

  /// Estados de la entrega, visibles en el menú de filtros. Sin "En curso":
  /// la lista ya muestra por defecto lo pendiente/en curso.
  AppFilterGroup _estadoFilterOptions() {
    const opciones = [
      (DeliveryStatus.completed, 'Completadas', LucideIcons.checkCircle),
      (DeliveryStatus.cancelled, 'Canceladas', LucideIcons.xCircle),
    ];
    return AppFilterGroup(
      title: 'Ver Entregas',
      options: [
        for (final (estado, label, icon) in opciones)
          AppFilterOption(
            label: label,
            icon: icon,
            selected: _historialEstado == estado,
            onTap: () {
              if (estado == _historialEstado) return;
              setState(() => _historialEstado = estado);
              _loadActivasOEntregas();
            },
          ),
      ],
    );
  }

  Widget _buildComboFilterBar() {
    final grupos = _agruparActivas();
    return AppTabFilter<_ComboPago>(
      selected: _comboFiltro!,
      onChanged: (combo) => setState(() => _comboFiltro = combo),
      options: [
        for (final combo in _ComboPago.values)
          (combo, '${combo.label} (${grupos[combo]!.length})'),
      ],
    );
  }

  Widget _buildProveedorHomeBody() {
    if (_loadingActivas) {
      return const AppListSkeleton();
    }
    if (_errorActivas != null) {
      return _buildErrorState(_errorActivas!, _loadActivasProveedor);
    }
    if (_activas.isEmpty) {
      return AppRefreshIndicator(
        onRefresh: _loadActivasProveedor,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(
              height: AppTheme.emptyStateBoxHeight,
              child: AppEmptyState(
                icon: LucideIcons.truck,
                title: 'Sin entregas pendientes',
                subtitle: 'Desliza hacia abajo para actualizar',
                circleBackground: false,
              ),
            ),
          ],
        ),
      );
    }

    final grupos = _agruparActivas();
    final filtro = _comboFiltro;
    final items = filtro == null ? _activas : grupos[filtro]!;
    final hayMasDeLasCargadas = _activasTotal > _activas.length;

    if (items.isEmpty) {
      return AppRefreshIndicator(
        onRefresh: _loadActivasProveedor,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(
              height: AppTheme.emptyStateBoxHeight,
              child: AppEmptyState(
                icon: LucideIcons.filterX,
                title: 'Sin resultados para este filtro',
                circleBackground: false,
              ),
            ),
          ],
        ),
      );
    }

    return ResponsivePhotoStack(
      items: [for (final item in items) _buildEntregaCard(item)],
      onRefresh: _loadActivasProveedor,
      header: hayMasDeLasCargadas
          ? Padding(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing12),
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing4),
              ),
              child: Text(
                'Mostrando $_activasLimit de $_activasTotal entregas activas. '
                'Valida o despacha algunas para ver el resto.',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 12),
                  color: AppTheme.textTertiary,
                ),
                textAlign: TextAlign.center,
              ),
            )
          : null,
    );
  }

  Widget _buildEntregaCard(EntregaListItem item) {
    final target = _unambiguousNextStatus(item.delivery);

    final puedeRegistrar =
        item.payment.estado == EstadoTransaccion.validada &&
        (item.delivery.estadoEntrega == DeliveryStatus.readyForPickup ||
            item.delivery.estadoEntrega == DeliveryStatus.inTransit);
    return _EntregaCard(
      // Sin esto, ListView.builder empareja widgets por posición, no por
      // identidad: al cambiar de filtro el contenido quedaba pegado.
      key: ValueKey(item.entregaId),
      item: item,
      isProveedor: true,
      onTap: () => _openDetalle(item),
      quickActionTarget: target,
      quickActionLabel: target != null
          ? DeliveryStatusFlow.quickActionLabel(target)
          : (puedeRegistrar ? 'Validar' : null),
      quickActionIcon: target == null && puedeRegistrar
          ? LucideIcons.qrCode
          : null,
      processingQuickAction: _processingQuickAction.contains(item.entregaId),
      onQuickAction: target != null
          ? () => _handleQuickAction(item, target)
          : (puedeRegistrar
                ? () => _handleRegistrarEntregaDesdeCard(item)
                : null),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const AppListSkeleton();
    }
    if (_error != null) {
      return _buildErrorState();
    }
    if (_items.isEmpty) {
      return _buildEmptyState();
    }

    return ResponsivePhotoStack(
      items: [for (final item in _items) _buildClientOrHistorialCard(item)],
      onRefresh: _loadEntregas,
      controller: _scrollController,
      footer: _loadingMore
          ? Padding(
              padding: EdgeInsets.symmetric(
                vertical: AppTheme.scale(context, AppTheme.spacing16),
              ),
              child: Center(
                child: SizedBox(
                  width: AppTheme.scale(context, AppTheme.spacing24),
                  height: AppTheme.scale(context, AppTheme.spacing24),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildClientOrHistorialCard(EntregaListItem item) {
    final canConfirm = !_isProveedor && _clientCanConfirm(item);
    // Si todavía no es turno del cliente pero ya se demoró, se le ofrece
    // escalar directo por chat.
    final canEscalate =
        !_isProveedor &&
        !canConfirm &&
        item.ordenId != null &&
        _isStalled(item);

    String? quickActionLabel;
    VoidCallback? onQuickAction;
    if (canConfirm) {
      quickActionLabel = 'No llegó';
      onQuickAction = () => _handleClientQuickAction(item);
    } else if (canEscalate) {
      quickActionLabel = 'Reclamar';
      onQuickAction = () => _openChatFor(item.ordenId!, item.counterpart.id);
    }

    return _EntregaCard(
      // Mismo motivo que en _buildEntregaCard: sin key, cambiar de filtro
      // podía dejar el contenido de una tarjeta pegado a otro ítem.
      key: ValueKey(item.entregaId),
      item: item,
      isProveedor: _isProveedor,
      onTap: () => _openDetalle(item),
      quickActionTarget: canConfirm ? DeliveryStatus.completed : null,
      quickActionLabel: quickActionLabel,
      processingQuickAction: _processingQuickAction.contains(item.entregaId),
      onQuickAction: onQuickAction,
    );
  }

  Widget _buildEmptyState() {
    // Solo alcanza esta vista el historial o la tab en vivo del cliente —
    // el proveedor tiene su propio cuerpo en _buildProveedorHomeBody().
    final estadoLabel = switch (_historialEstado) {
      DeliveryStatus.completed => 'completadas',
      DeliveryStatus.cancelled => 'canceladas',
      _ => '',
    };
    return AppRefreshIndicator(
      onRefresh: _loadEntregas,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: AppTheme.emptyStateBoxHeight,
            child: AppEmptyState(
              icon: _isHistorial ? LucideIcons.filterX : LucideIcons.truck,
              title: _isHistorial
                  ? 'Sin entregas $estadoLabel'
                  : 'Sin entregas pendientes',
              subtitle: _isHistorial
                  ? 'Desliza hacia abajo para actualizar'
                  : 'Cuando un pago sea validado podrás seguir tu entrega acá.',
              circleBackground: false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState([String? message, VoidCallback? onRetry]) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon64,
              color: AppTheme.errorColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              message ?? _error ?? 'No se pudieron cargar las entregas.',
              style: AppTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            ElevatedButton.icon(
              onPressed: onRetry ?? _loadEntregas,
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

// Tarjeta-foto: misma estrategia que `OfertaPendienteCard` — la imagen
// ocupa toda la tarjeta y la info de gestión se superpone con un scrim.
class _EntregaCard extends StatefulWidget {
  final EntregaListItem item;
  final bool isProveedor;
  final VoidCallback onTap;

  // Acción rápida: avanzar el estado sin entrar al detalle. Solo se pasa
  // cuando hay un único siguiente estado posible (caso no ambiguo).
  final DeliveryStatus? quickActionTarget;
  final String? quickActionLabel;
  final bool processingQuickAction;
  final VoidCallback? onQuickAction;

  final IconData? quickActionIcon;

  const _EntregaCard({
    super.key,
    required this.item,
    required this.isProveedor,
    required this.onTap,
    this.quickActionTarget,
    this.quickActionLabel,
    this.processingQuickAction = false,
    this.onQuickAction,
    this.quickActionIcon,
  });

  @override
  State<_EntregaCard> createState() => _EntregaCardState();
}

class _EntregaCardState extends State<_EntregaCard> {
  // Arranca colapsado — el código es el dato que hay que ver de un vistazo,
  // el resto se despliega con la flecha (mismo patrón que MetricasCard).
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isProveedor = widget.isProveedor;
    final entrega = item.delivery;
    final counterpartLabel =
        '${isProveedor ? 'Cliente' : 'Negocio'}: ${item.counterpart.nombre}';
    final deliveryTypeLabel = entrega.deliveryType == DeliveryType.store
        ? 'Retiro en el local'
        : 'Envío a domicilio';
    final deliveryTypeIcon = entrega.deliveryType == DeliveryType.store
        ? LucideIcons.store
        : LucideIcons.truck;
    final metodoPagoLabel = item.payment.esPagoLocal
        ? 'Pago en el local'
        : 'Transferencia';
    // El proveedor ya no tiene acción disponible: solo falta que el cliente
    // confirme recepción. Se hace explícito para que no parezca atascado.
    final esperandoCliente =
        isProveedor &&
        entrega.estadoEntrega != DeliveryStatus.completed &&
        entrega.estadoEntrega != DeliveryStatus.cancelled &&
        DeliveryStatusFlow.availableProviderStatuses(
          entrega.deliveryType,
          entrega.estadoEntrega,
        ).isEmpty;

    // Del lado cliente: a quién le toca actuar ahora mismo, para que la
    // tarjeta comunique responsabilidad y no solo un estado pasivo.
    final isTerminal =
        entrega.estadoEntrega == DeliveryStatus.completed ||
        entrega.estadoEntrega == DeliveryStatus.cancelled;
    final clienteDebeConfirmar =
        !isProveedor &&
        item.payment.estado == EstadoTransaccion.validada &&
        (entrega.estadoEntrega == DeliveryStatus.readyForPickup ||
            entrega.estadoEntrega == DeliveryStatus.inTransit);

    // El código se pierde fácil si solo vive en el detalle: se muestra
    // también acá mientras es el turno del cliente de mostrarlo. Nunca se
    // muestra al proveedor: es él quien debe pedírselo al cliente, y el
    // backend ya no lo incluye en su respuesta.
    final codigoEntrega = entrega.codigoConfirmacion;
    final mostrarCodigo =
        clienteDebeConfirmar && (codigoEntrega?.isNotEmpty ?? false);
    final timelineSteps = DeliveryStatusFlow.timelineStatusesForDisplay(
      entrega.deliveryType,
      entrega.estadoEntrega,
    );
    final stepIndex = timelineSteps.indexOf(entrega.estadoEntrega);
    // De quién es el turno ahora mismo (vía LiveTicker) — al proveedor solo
    // se avisa cuando ya no depende de él.
    final showTurnoMessage =
        !isTerminal && (isProveedor ? esperandoCliente : true);
    final bottomIcons = isProveedor
        ? _buildProviderBottomIcons(context)
        : _buildClientBottomIcons(context);

    return ClipRect(
      // El tap a detalle vive solo en los bloques de texto de arriba/abajo,
      // para no competir con el gesto de deslizar el carrusel de fotos.
      child: Stack(
        fit: StackFit.expand,
        children: [
          _EntregaBg(ordenId: item.ordenId, titulo: item.titulo),
          // Scrim inferior para legibilidad del texto
          IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    AppTheme.black.withValues(alpha: 0.80),
                  ],
                  stops: const [0.80, 1.0],
                ),
              ),
            ),
          ),
          // Bloque agrupado arriba con lo que pidió el cliente, turno y
          // progreso — mismo criterio que OfertaPendienteCard en "Paga".
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing10),
            left: AppTheme.scale(context, AppTheme.spacing10),
            right: AppTheme.scale(context, AppTheme.spacing10),
            // Uno de los dos bloques que abren el detalle; la franja de la
            // flecha gana su propio toque por ser un descendiente con gesto.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.summaryCardBackground,
                  borderRadius: BorderRadius.circular(AppTheme.radius12),
                ),
                // clipBehavior recorta las esquinas cuadradas de la franja
                // con el mismo radio redondeado del bloque.
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        AppTheme.scale(context, AppTheme.spacing9),
                        AppTheme.scale(context, AppTheme.spacing6),
                        AppTheme.scale(context, AppTheme.spacing9),
                        AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_expanded) ...[
                            Text(
                              _entregaDistintivo(item),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.white,
                                // Mismo tamaño que el resto de los banners
                                // unificados (Pide/Paga/Oferta/Cobra).
                                fontSize: AppTheme.scaleText(context, 12),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (isProveedor) ...[
                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing2,
                                ),
                              ),
                              Text(
                                counterpartLabel,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.captionStrong.copyWith(
                                  fontFamily: AppTheme.fontFamily,
                                  fontWeight: FontWeight.w700,
                                  fontSize: AppTheme.scaleText(context, 12),
                                  color: AppTheme.white,
                                ),
                              ),
                            ],
                          ],
                          // A quién le toca actuar va antes que el código:
                          // es el dato más urgente, el código es referencia.
                          if (showTurnoMessage) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing4,
                              ),
                            ),
                            // LiveTicker: "hace X" se recalcula sola, sin
                            // esperar a que algo más reconstruya la tarjeta.
                            LiveTicker(
                              builder: (context) {
                                final elapsedLabel = _elapsedLabel();
                                return _StatusBadge(
                                  icon: LucideIcons.clock3,
                                  color: (isProveedor || clienteDebeConfirmar)
                                      ? AppTheme.infoColor
                                      : AppTheme.warningColor,
                                  labelWidget: RichText(
                                    text: TextSpan(
                                      style: TextStyle(
                                        color: AppTheme.white,
                                        fontSize: AppTheme.scaleText(
                                          context,
                                          12,
                                        ),
                                        fontWeight: FontWeight.w700,
                                        fontFamily: AppTheme.fontFamily,
                                      ),
                                      children: [
                                        if (isProveedor)
                                          const TextSpan(
                                            text:
                                                'Esperando confirmación del '
                                                'cliente',
                                          )
                                        else ...[
                                          TextSpan(
                                            text: clienteDebeConfirmar
                                                ? 'Confirma la recepción de tu pedido'
                                                : 'A cargo de ',
                                          ),
                                          if (!clienteDebeConfirmar)
                                            TextSpan(
                                              text: item.counterpart.nombre,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                        ],
                                        if (elapsedLabel != null)
                                          TextSpan(text: ' · $elapsedLabel'),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                          if (_expanded) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing2,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  deliveryTypeIcon,
                                  size: AppTheme.scale(
                                    context,
                                    AppTheme.icon12,
                                  ),
                                  color: AppTheme.white,
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing2,
                                  ),
                                ),
                                Text(
                                  deliveryTypeLabel,
                                  style: AppTheme.captionStrong.copyWith(
                                    fontFamily: AppTheme.fontFamily,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.white,
                                    fontSize: AppTheme.scaleText(context, 12),
                                  ),
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing6,
                                  ),
                                ),
                                Icon(
                                  LucideIcons.banknote,
                                  size: AppTheme.scale(
                                    context,
                                    AppTheme.icon12,
                                  ),
                                  color: AppTheme.white,
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing2,
                                  ),
                                ),
                                Text(
                                  metodoPagoLabel,
                                  style: AppTheme.captionStrong.copyWith(
                                    fontFamily: AppTheme.fontFamily,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.white,
                                    fontSize: AppTheme.scaleText(context, 12),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (mostrarCodigo) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing2,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.qrCode,
                                  size: AppTheme.scale(
                                    context,
                                    AppTheme.icon14,
                                  ),
                                  color: AppTheme.primaryColor,
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing4,
                                  ),
                                ),
                                Text(
                                  'Código: $codigoEntrega',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontFamily,
                                    fontSize: AppTheme.scaleText(context, 12),
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.white,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          // Progreso de la entrega — reemplaza al badge
                          // suelto de "Estado" cuando sí hay pasos.
                          if (stepIndex >= 0) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing6,
                              ),
                            ),
                            SizedBox(
                              width: double.infinity,
                              child: _DeliveryStepper(
                                steps: timelineSteps,
                                currentIndex: stepIndex,
                                deliveryType: entrega.deliveryType,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Franja de la flecha (mismo patrón que MetricasCard):
                    // toda la franja es tappable, no solo el ícono.
                    SizedBox(
                      width: double.infinity,
                      child: Material(
                        color: AppTheme.white.withValues(alpha: 0.08),
                        child: InkWell(
                          onTap: () => setState(() => _expanded = !_expanded),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: AppTheme.scale(
                                context,
                                AppTheme.spacing4,
                              ),
                            ),
                            child: Center(
                              child: Icon(
                                _expanded
                                    ? LucideIcons.chevronUp
                                    : LucideIcons.chevronDown,
                                size: AppTheme.scale(context, AppTheme.icon18),
                                color: AppTheme.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Abajo: fallback de estado (sin stepper, ej. cancelado) + íconos
          // de acción en cápsula clara.
          Positioned(
            left: AppTheme.scale(context, AppTheme.spacing12),
            right: AppTheme.scale(context, AppTheme.spacing12),
            bottom: AppTheme.scale(context, AppTheme.spacing10),
            // El otro de los dos bloques que abren el detalle; los íconos
            // de `IgIconsPill` siguen ganando su propio tap.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (stepIndex < 0) ...[
                    Center(
                      child: _StatusBadge(
                        label: entrega.estadoEntrega.label,
                        color: _deliveryStatusColor(entrega.estadoEntrega),
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                  ],
                  if (bottomIcons.isNotEmpty)
                    Center(
                      child: IgIconsPill(
                        color: AppTheme.surfaceSubtle,
                        children: bottomIcons,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildClientBottomIcons(BuildContext context) {
    final item = widget.item;
    final icons = <Widget>[
      if (item.ordenId != null)
        _EntregaCallButton(
          ordenId: item.ordenId!,
          counterpartName: item.counterpart.nombre,
        ),
      // Toda la tarjeta ya abre el detalle al tocarla (ver GestureDetectors
      // más arriba), pero eso no es evidente sin un afordancia explícita
      // junto a Llamar -- de ahí este ícono, puramente redundante con
      // widget.onTap.
      _EntregaContactIcon(
        icon: LucideIcons.eye,
        onTap: widget.onTap,
        label: 'Ver',
        color: AppTheme.black,
      ),
      if (widget.quickActionLabel != null)
        widget.processingQuickAction
            ? Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing6),
                ),
                child: SizedBox(
                  width: AppTheme.scale(context, AppTheme.spacing24),
                  height: AppTheme.scale(context, AppTheme.spacing24),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.black,
                  ),
                ),
              )
            : IgIconButton(
                icon:
                    widget.quickActionIcon ??
                    _quickActionIcon(widget.quickActionTarget),
                label: widget.quickActionLabel,
                color: AppTheme.black,
                size: AppTheme.icon20,
                onTap: widget.onQuickAction,
              ),
    ];

    return icons;
  }

  /// Acción rápida del proveedor (avanzar de estado) — misma cápsula clara
  /// que usa el cliente, en vez de flotar suelta sobre la foto.
  List<Widget> _buildProviderBottomIcons(BuildContext context) {
    final icons = <Widget>[
      // Mismo motivo que en _buildClientBottomIcons: el proveedor hoy no
      // tiene ningún ícono de contacto en esta píldora, así que "Ver" es la
      // única afordancia explícita de que la tarjeta abre el detalle.
      _EntregaContactIcon(
        icon: LucideIcons.eye,
        onTap: widget.onTap,
        label: 'Ver',
        color: AppTheme.black,
      ),
    ];
    if (widget.quickActionLabel == null) return icons;
    icons.add(
      widget.processingQuickAction
          ? Padding(
              padding: EdgeInsets.all(
                AppTheme.scale(context, AppTheme.spacing6),
              ),
              child: SizedBox(
                width: AppTheme.scale(context, AppTheme.spacing24),
                height: AppTheme.scale(context, AppTheme.spacing24),
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.black,
                ),
              ),
            )
          : IgIconButton(
              icon:
                  widget.quickActionIcon ??
                  _quickActionIcon(widget.quickActionTarget),
              label: widget.quickActionLabel,
              color: AppTheme.black,
              size: AppTheme.scale(context, AppTheme.icon20),
              onTap: widget.onQuickAction,
            ),
    );
    return icons;
  }

  // `target` es null en la acción de escalamiento (avisarle al negocio que
  // se está demorando), que no corresponde a ningún cambio de estado.
  IconData _quickActionIcon(DeliveryStatus? target) {
    switch (target) {
      case DeliveryStatus.inPreparation:
        return LucideIcons.playCircle;
      case DeliveryStatus.readyForPickup:
        return LucideIcons.package;
      case DeliveryStatus.inTransit:
        return LucideIcons.truck;
      case null:
        return LucideIcons.messageCircleQuestionMark;
      default:
        return LucideIcons.checkCircle;
    }
  }

  // Hace cuánto está en su estado actual — usa `updatedAt` como proxy de
  // "tiempo estancado" sin campos nuevos.
  String? _elapsedLabel() {
    final reference = widget.item.updatedAt;
    if (reference == null) return null;
    final diff = DateTime.now().difference(reference);
    if (diff.inDays > 0) return 'hace ${diff.inDays} d';
    if (diff.inHours > 0) return 'hace ${diff.inHours} h';
    if (diff.inMinutes > 0) return 'hace ${diff.inMinutes} min';
    return 'hace instantes';
  }

  Color _deliveryStatusColor(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.pendingPreparation:
        return AppTheme.warningColor;
      case DeliveryStatus.inPreparation:
      case DeliveryStatus.readyForPickup:
      case DeliveryStatus.inTransit:
        return AppTheme.primaryColor;
      case DeliveryStatus.delivered:
      case DeliveryStatus.completed:
        return AppTheme.successColor;
      case DeliveryStatus.disputed:
      case DeliveryStatus.incident:
      case DeliveryStatus.cancelled:
        return AppTheme.errorColor;
    }
  }
}

// ── Contacto rápido con el proveedor desde la tarjeta de la lista ─────────

class _EntregaContactIcon extends StatelessWidget {
  final IconData? icon;
  final bool isLoading;
  final VoidCallback? onTap;

  // Mismo lenguaje visual que los íconos de "Paga": glyph + etiqueta
  // debajo, en el color que le pase el padre.
  final String? label;
  final Color color;

  const _EntregaContactIcon({
    this.icon,
    this.isLoading = false,
    this.onTap,
    this.label,
    this.color = AppTheme.white,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = onTap == null ? color.withValues(alpha: 0.4) : color;

    // Mismo PillActionEffect + ancho fijo que IgIconButton, para que este
    // botón quede simétrico y con el mismo hover/press que el resto de la
    // píldora.
    return PillActionEffect(
      onTap: onTap,
      builder: (context, active) {
        final effectiveColor = active ? pillActionPaleRed() : baseColor;
        final glyph = isLoading
            ? SizedBox(
                width: AppTheme.scale(context, AppTheme.spacing20),
                height: AppTheme.scale(context, AppTheme.spacing20),
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: effectiveColor,
                ),
              )
            : Icon(icon, size: AppTheme.icon20, color: effectiveColor);

        return Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing6)),
          child: label == null
              ? glyph
              : SizedBox(
                  width: AppTheme.scale(context, 64),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      glyph,
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      Text(
                        label!,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: effectiveColor,
                          fontSize: AppTheme.scaleText(context, 12),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _EntregaCallButton extends StatefulWidget {
  final int ordenId;
  final String counterpartName;

  const _EntregaCallButton({
    required this.ordenId,
    required this.counterpartName,
  });

  @override
  State<_EntregaCallButton> createState() => _EntregaCallButtonState();
}

class _EntregaCallButtonState extends State<_EntregaCallButton> {
  final _ofertaService = OfertaService();
  final _solicitudService = SolicitudService();
  bool _loading = false;
  int? _proveedorUsuarioId;

  @override
  void dispose() {
    _ofertaService.dispose();
    _solicitudService.dispose();
    super.dispose();
  }

  // La tarjeta solo trae el id de la oferta, así que resolvemos el usuario
  // del proveedor bajo demanda, una sola vez.
  Future<int?> _resolveProveedorUsuarioId() async {
    if (_proveedorUsuarioId != null) return _proveedorUsuarioId;
    final oferta = await _ofertaService.getOfferById(widget.ordenId);
    final detalle = await _solicitudService.getRequestOfferDetail(
      oferta.solicitudId,
      oferta.id,
    );
    _proveedorUsuarioId = detalle.proveedor?.usuarioId;
    return _proveedorUsuarioId;
  }

  Future<void> _ensureAndCall() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final userId = await _resolveProveedorUsuarioId();
      if (!mounted) return;
      if (userId == null) {
        AppDialog.blocked(
          context,
          title: 'Error',
          message: 'No se pudo obtener el contacto del negocio.',
        );
        return;
      }
      final call = context.read<CallService>();
      if (call.hasActiveCall) return;
      await call.initiateCall(
        proveedorUsuarioId: userId,
        proveedorName: widget.counterpartName,
        onReady: goToActiveCallScreen,
      );
    } catch (e) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error de llamada',
          message: AppErrorMessages.fromException(e),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<CallService>(
      builder: (context, call, _) {
        final disabled = call.hasActiveCall || _loading;
        return _EntregaContactIcon(
          icon: _loading ? null : LucideIcons.video,
          isLoading: _loading,
          onTap: disabled ? null : _ensureAndCall,
          label: 'Llamar',
          color: AppTheme.black,
        );
      },
    );
  }
}

// ── Fondo: imagen de la oferta, su proforma en PDF, texto de evidencia, o
// degradado con inicial como último recurso ──────────────────────────────

class _EntregaBg extends StatefulWidget {
  final int? ordenId;
  final String titulo;

  const _EntregaBg({required this.ordenId, required this.titulo});

  @override
  State<_EntregaBg> createState() => _EntregaBgState();
}

class _EntregaBgState extends State<_EntregaBg> {
  final _ofertaService = OfertaService();
  late final Future<OfertaResponse?> _ofertaFuture;
  Future<String>? _pdfPathFuture;

  /// Todas las fotos, en orden -- se cae a `imagenId` (portada) si
  /// `imagenesIds` viene vacía (ofertas de antes de la multi-imagen).
  List<String> _fotos(OfertaResponse oferta) {
    if (oferta.imagenesIds.isNotEmpty) return oferta.imagenesIds;
    return oferta.imagenId != null ? [oferta.imagenId!] : const [];
  }

  @override
  void initState() {
    super.initState();
    _ofertaFuture = _loadOferta();
  }

  Future<OfertaResponse?> _loadOferta() async {
    final ordenId = widget.ordenId;
    if (ordenId == null) return null;
    try {
      final oferta = await _ofertaService.getOfferById(ordenId);
      if (_fotos(oferta).isEmpty && oferta.tieneProforma) {
        _pdfPathFuture = _loadPdf(oferta.id);
      }
      return oferta;
    } catch (_) {
      return null;
    }
  }

  Future<String> _loadPdf(int ofertaId) async {
    final bytes = await _ofertaService.getOfferProformaBytes(ofertaId);
    final dir = await Directory.systemTemp.createTemp('proforma_entrega_bg_');
    final file = File('${dir.path}/proforma_$ofertaId.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  void dispose() {
    _ofertaService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<OfertaResponse?>(
      future: _ofertaFuture,
      builder: (_, ofertaSnapshot) {
        if (ofertaSnapshot.connectionState != ConnectionState.done) {
          return Container(
            color: AppTheme.surfaceSubtle,
            child: const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            ),
          );
        }

        final oferta = ofertaSnapshot.data;
        final fotos = oferta != null ? _fotos(oferta) : const <String>[];

        if (fotos.isNotEmpty) {
          // `ImageCarousel` maneja su propio tap/swipe -- el tap a detalle
          // vive en los bloques de texto, no acá encima de la foto.
          return ImageCarousel(
            imagenIds: fotos,
            fetch: _ofertaService.getOfferImageBytes,
            bottomInset: 70,
          );
        }

        if (oferta?.tieneProforma ?? false) {
          return FutureBuilder<String>(
            future: _pdfPathFuture,
            builder: (_, snapshot) {
              if (!snapshot.hasData) return _fallback(context);
              // Solo vista previa -- sin gestos propios para que el tap de
              // la tarjeta (que abre el detalle) siga funcionando encima.
              return IgnorePointer(
                child: PDFView(
                  filePath: snapshot.data!,
                  enableSwipe: false,
                  swipeHorizontal: false,
                  autoSpacing: false,
                  pageFling: false,
                  fitPolicy: FitPolicy.BOTH,
                ),
              );
            },
          );
        }

        final descripcion = oferta?.descripcionEvidencia;
        if (descripcion != null && descripcion.trim().isNotEmpty) {
          return Container(
            color: AppTheme.black,
            alignment: Alignment.center,
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing24),
            ),
            child: SingleChildScrollView(
              child: Text(
                descripcion,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.white,
                  fontWeight: FontWeight.w800,
                  fontSize: AppTheme.scaleText(context, 20),
                  height: 1.4,
                ),
              ),
            ),
          );
        }

        return _fallback(context);
      },
    );
  }

  Widget _fallback(BuildContext context) {
    final initial = widget.titulo.isNotEmpty
        ? widget.titulo[0].toUpperCase()
        : 'P';
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.primaryColor, AppTheme.primaryColor],
        ),
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: AppTheme.icon64,
            fontWeight: FontWeight.w900,
            color: AppTheme.white.withValues(alpha: 0.20),
          ),
        ),
      ),
    );
  }
}

// ── Badge sólido de estado, legible sobre foto ─────────────────────────────

class _StatusBadge extends StatelessWidget {
  final String? label;
  final Color color;
  final IconData? icon;

  // Override para contenido con estilos mixtos (ej. "A cargo de" en peso
  // normal + nombre del negocio en negrita); reemplaza el `Text` de `label`.
  final Widget? labelWidget;

  const _StatusBadge({
    this.label,
    required this.color,
    this.icon,
    this.labelWidget,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing10),
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: AppTheme.scale(context, 12),
              color: AppTheme.white,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
          ],
          labelWidget ??
              Text(
                label ?? '',
                style: TextStyle(
                  color: AppTheme.white,
                  fontSize: AppTheme.scaleText(context, 12),
                  fontWeight: FontWeight.w800,
                ),
              ),
        ],
      ),
    );
  }
}

// ── Progreso de la entrega: a todo el ancho, con la etiqueta de cada paso
// debajo de su punto ───────────────────────────────────────────────────────
class _DeliveryStepper extends StatelessWidget {
  final List<DeliveryStatus> steps;
  final int currentIndex;
  final DeliveryType deliveryType;

  const _DeliveryStepper({
    required this.steps,
    required this.currentIndex,
    required this.deliveryType,
  });

  @override
  Widget build(BuildContext context) {
    // Sin fondo/padding propio: vive dentro del bloque de info, que ya
    // trae su propio contenedor azul marino.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Expanded(
            child: _DeliveryStepperStep(
              icon: _iconForStatus(steps[i]),
              label: DeliveryStatusFlow.statusLabel(steps[i], deliveryType),
              done: i < currentIndex,
              current: i == currentIndex,
              connectBefore: i > 0,
              connectAfter: i < steps.length - 1,
              connectBeforeActive: i <= currentIndex,
              connectAfterActive: i < currentIndex,
            ),
          ),
      ],
    );
  }

  IconData _iconForStatus(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.pendingPreparation:
      case DeliveryStatus.inPreparation:
        return LucideIcons.package;
      case DeliveryStatus.readyForPickup:
        return LucideIcons.store;
      case DeliveryStatus.inTransit:
        return LucideIcons.truck;
      case DeliveryStatus.delivered:
        return LucideIcons.packageCheck;
      case DeliveryStatus.completed:
        return LucideIcons.checkCheck;
      case DeliveryStatus.disputed:
        return LucideIcons.messageSquareWarning;
      case DeliveryStatus.incident:
        return LucideIcons.triangleAlert;
      case DeliveryStatus.cancelled:
        return LucideIcons.x;
    }
  }
}

class _DeliveryStepperStep extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool done;
  final bool current;
  final bool connectBefore;
  final bool connectAfter;
  final bool connectBeforeActive;
  final bool connectAfterActive;

  const _DeliveryStepperStep({
    required this.icon,
    required this.label,
    required this.done,
    required this.current,
    required this.connectBefore,
    required this.connectAfter,
    required this.connectBeforeActive,
    required this.connectAfterActive,
  });

  @override
  Widget build(BuildContext context) {
    final reached = done || current;
    final dotSize = AppTheme.scale(context, 20);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                height: 3,
                color: connectBefore
                    ? (connectBeforeActive
                          ? AppTheme.primaryColor
                          : AppTheme.onDarkMedium)
                    : Colors.transparent,
              ),
            ),
            Container(
              width: dotSize,
              height: dotSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: reached ? AppTheme.primaryColor : AppTheme.onDarkMedium,
              ),
              child: Icon(icon, size: dotSize * 0.6, color: AppTheme.white),
            ),
            Expanded(
              child: Container(
                height: 3,
                color: connectAfter
                    ? (connectAfterActive
                          ? AppTheme.primaryColor
                          : AppTheme.onDarkMedium)
                    : Colors.transparent,
              ),
            ),
          ],
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.captionStrong.copyWith(
            fontFamily: AppTheme.fontFamily,
            fontWeight: current ? FontWeight.w700 : FontWeight.w600,
            fontSize: AppTheme.scaleText(context, 13),
            color: reached
                ? AppTheme.white
                : AppTheme.white.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}
