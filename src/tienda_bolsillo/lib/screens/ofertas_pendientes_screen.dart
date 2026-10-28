import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/business_rules_config.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/screens/transacciones_list_screen.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/service/nav_badge_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/app_tab_filter.dart';
import 'package:tienda_bolsillo/widgets/cliente/oferta_pendiente_card.dart';
import 'package:tienda_bolsillo/widgets/cliente/pagar_pedido_panel.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/widgets/responsive_photo_stack.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class OfertasPendientesScreen extends StatefulWidget {
  /// `true` como tab del shell; `false` (default) cuando se empuja
  /// standalone, ej. desde una notificación de oferta.
  final bool isEmbedded;

  const OfertasPendientesScreen({super.key, this.isEmbedded = false});

  @override
  State<OfertasPendientesScreen> createState() =>
      _OfertasPendientesScreenState();
}

class _OfertasPendientesScreenState extends State<OfertasPendientesScreen> {
  final _solicitudService = SolicitudService();

  OrdenOfertas _orden = OrdenOfertas.mejorPrecio;

  // Secciones: lista de (solicitud, ofertas)
  List<_Seccion> _secciones = [];
  bool _loading = true;
  String? _error;

  // Pedidos ya aceptados que solo esperan el pago. Van en una franja fija
  // arriba: tienen reloj corriendo, perderlos en el carrusel pierde la reserva.
  List<OfertaPendientePagoItem> _porPagar = [];

  // Contadores por chip del _SortBar. Se mantienen en null solo hasta la
  // primera carga; luego conservan el último valor para no parpadear.
  int? _totalGeneral;
  int? _totalRapidez;

  // Umbrales del filtro "Rapidez", configurables en tiempo de ejecución
  // (ver BusinessRulesConfig) en vez de hardcodeados.
  int _domicilioMaxMinutos = 60;
  int _retiroMaxMinutos = 20;

  // Refresco automático ante eventos FCM de oferta (ver OfertasRefreshSignal).
  OfertasRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _loadUmbrales();
    _load();
    _loadPorPagar();
    _refreshSignal = context.read<OfertasRefreshSignal>();
    _refreshSignal!.addListener(_onOfertaEvent);
  }

  /// Coalesce ráfagas de eventos FCM cercanos en un solo refresh.
  void _onOfertaEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted) {
        _load(silent: _secciones.isNotEmpty);
        _loadPorPagar();
      }
    });
  }

  /// Un fallo acá no puede tumbar la pantalla: las ofertas para comparar son
  /// el contenido principal y deben seguir viéndose.
  Future<void> _loadPorPagar() async {
    try {
      final resp = await _solicitudService.getOfertasPendientesPago(limit: 20);
      if (!mounted) return;
      setState(() => _porPagar = resp.items);
    } catch (_) {
      if (!mounted) return;
      setState(() => _porPagar = []);
    }
  }

  Future<void> _pagar(OfertaPendientePagoItem pedido) async {
    final pagado = await showPagarPedidoPanel(context, pedido: pedido);
    if (pagado != true || !mounted) return;
    AppTheme.showSuccessToast(
      context,
      'Comprobante enviado. El negocio lo revisará en breve.',
    );
    _loadPorPagar();
    context.read<EntregasRefreshSignal>().notify();
  }

  Future<void> _loadUmbrales() async {
    final domicilio = await BusinessRulesConfig.getDomicilioMaxMinutos();
    final retiro = await BusinessRulesConfig.getRetiroMaxMinutos();
    if (!mounted) return;
    setState(() {
      _domicilioMaxMinutos = domicilio;
      _retiroMaxMinutos = retiro;
    });
  }

  bool _calificaRapidez(OfertaOrdenada oferta) {
    final domicilio = oferta.logistica.envioDomicilio?.tiempoEstimadoMinutos;
    if (domicilio != null && domicilio <= _domicilioMaxMinutos) return true;
    final retiro = oferta.logistica.retiroTienda?.tiempoEstimadoMinutos;
    if (retiro != null && retiro <= _retiroMaxMinutos) return true;
    return false;
  }

  @override
  void dispose() {
    _solicitudService.dispose();
    _refreshSignal?.removeListener(_onOfertaEvent);
    _refreshDebounce?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      // 1. Solicitudes activas del cliente
      final resp = await _solicitudService.getMyRequests(
        estados: [EstadoSolicitudEnum.activo.value],
        limit: 50,
      );

      // 2. Solo las que tienen ofertas
      final conOfertas = resp.items
          .where((s) => s.cantidadOfertas > 0)
          .toList();

      // 3. Cargar ofertas de cada solicitud en paralelo. El backend ya
      // ordena por tiempo mínimo entre modalidades para "mejor_tiempo" --
      // antes se pedía "mejor_precio" y se reordenaba acá mismo, pero eso
      // solo alcanzaba a la página ya cargada, no al total de ofertas.
      final futures = conOfertas.map(
        (s) => _solicitudService
            .getRequestOffers(s.id, orden: _orden, limit: 20)
            .then((r) => _Seccion(solicitud: s, ofertas: r.items))
            .catchError((_) => _Seccion(solicitud: s, ofertas: const [])),
      );

      final rawSecciones = await Future.wait(futures);

      // Totales independientes del orden: Precio/Cercanía muestran el total
      // real, Rapidez cuenta solo las que cumplen el umbral de tiempo.
      final totalGeneral = rawSecciones.fold<int>(
        0,
        (sum, s) => sum + s.ofertas.length,
      );
      final totalRapidez = rawSecciones.fold<int>(
        0,
        (sum, s) => sum + s.ofertas.where(_calificaRapidez).length,
      );

      // El orden ya viene correcto del backend (`mejor_tiempo`); acá solo
      // se filtran las que no cumplen el umbral de rapidez, sin alterar
      // el orden en el que llegaron.
      var secciones = rawSecciones;
      if (_orden == OrdenOfertas.mejorTiempo) {
        secciones = secciones
            .map(
              (s) => _Seccion(
                solicitud: s.solicitud,
                ofertas: s.ofertas.where(_calificaRapidez).toList(),
              ),
            )
            .toList();
      }

      if (!mounted) return;
      setState(() {
        _secciones = secciones.where((s) => s.ofertas.isNotEmpty).toList();
        _totalGeneral = totalGeneral;
        _totalRapidez = totalRapidez;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = 'No se pudieron cargar las ofertas. Intenta de nuevo.';
        _loading = false;
      });
    }
  }

  Future<void> _onRefresh() => _load();

  void _onOrdenChanged(OrdenOfertas orden) {
    if (_orden == orden) return;
    setState(() => _orden = orden);
    _load();
  }

  void _onOfertaAceptada(int solicitudId) {
    // Recargar para reflejar el cambio de estado
    _load();
  }

  static const _ordenOpciones = [
    (OrdenOfertas.masCercano, 'Cercanía'),
    (OrdenOfertas.mejorPrecio, 'Precio'),
    (OrdenOfertas.mejorTiempo, 'Rapidez'),
  ];

  int? _countFor(OrdenOfertas value) =>
      value == OrdenOfertas.mejorTiempo ? _totalRapidez : _totalGeneral;

  /// "Aceptados"/"Anulados" no son un filtro de esta pantalla: son un
  /// atajo directo al historial de pagos.
  void _abrirHistorial(EstadoTransaccion estado) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransaccionesListScreen(estadoFiltro: estado),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Paga',
      backgroundColor: AppTheme.surfaceSubtle,
      // Cercanía/Precio/Rapidez es el filtro que más se usa acá: se queda
      // siempre visible en vez de esconderse en el menú ⋮.
      filters: AppTabFilter<OrdenOfertas>(
        selected: _orden,
        onChanged: _onOrdenChanged,
        options: [
          for (final (value, label) in _ordenOpciones)
            (
              value,
              _countFor(value) != null ? '$label (${_countFor(value)})' : label,
            ),
        ],
      ),
      // "Aceptados"/"Anulados" no filtran esta pantalla: navegan al
      // historial de comprobantes, sin marca de selección.
      actions: widget.isEmbedded
          ? [
              AppFilterButton(
                groups: [
                  AppFilterGroup(
                    title: 'Ver Comprobantes',
                    options: [
                      AppFilterOption(
                        label: 'Aceptados',
                        icon: LucideIcons.checkCircle,
                        onTap: () =>
                            _abrirHistorial(EstadoTransaccion.validada),
                      ),
                      AppFilterOption(
                        label: 'Anulados',
                        icon: LucideIcons.xCircle,
                        onTap: () => _abrirHistorial(EstadoTransaccion.anulada),
                      ),
                    ],
                  ),
                ],
              ),
            ]
          : null,
      body: Column(
        children: [
          for (final pedido in _porPagar)
            _PorPagarStrip(pedido: pedido, onPagar: () => _pagar(pedido)),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          color: AppTheme.primaryColor,
          strokeWidth: 2,
        ),
      );
    }

    if (_error != null) {
      return AppRefreshIndicator(
        onRefresh: _onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: AppTheme.emptyStateBoxHeight,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing24),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.circleAlert,
                        size: AppTheme.icon48,
                        color: AppTheme.textTertiary,
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      Text(
                        _error!,
                        style: AppTheme.bodyMedium.copyWith(
                          fontFamily: AppTheme.fontFamily,
                          color: AppTheme.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(
                          LucideIcons.refreshCw,
                          size: AppTheme.icon16,
                        ),
                        label: Text(
                          'Reintentar',
                          style: AppTheme.bodyMedium.copyWith(
                            fontFamily: AppTheme.fontFamily,
                            color: AppTheme.white,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.primaryColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AppTheme.borderRadiusLarge,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_secciones.isEmpty) {
      return AppRefreshIndicator(
        onRefresh: _onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: AppTheme.emptyStateBoxHeight,
              child: const AppEmptyState(
                icon: LucideIcons.inbox,
                title: 'Sin ofertas por ahora',
                subtitle: 'Desliza hacia abajo para actualizar',
                circleBackground: false,
              ),
            ),
          ],
        ),
      );
    }

    return ResponsivePhotoStack(
      items: [
        for (final seccion in _secciones)
          for (final oferta in seccion.ofertas)
            _OfertaPendienteItem(
              seccion: seccion,
              oferta: oferta,
              criterioOrden: _orden,
              onOfertaAceptada: () => _onOfertaAceptada(seccion.solicitud.id),
            ),
      ],
      onRefresh: _onRefresh,
    );
  }
}

// ── Página de una oferta individual (con contexto del pedido) ─────────────────

class _OfertaPendienteItem extends StatelessWidget {
  final _Seccion seccion;
  final OfertaOrdenada oferta;
  final OrdenOfertas criterioOrden;
  final VoidCallback onOfertaAceptada;

  const _OfertaPendienteItem({
    required this.seccion,
    required this.oferta,
    required this.criterioOrden,
    required this.onOfertaAceptada,
  });

  @override
  Widget build(BuildContext context) {
    void clearBadgeAndReload() {
      context.read<NavBadgeSignal>().clearOferta(
        seccion.solicitud.id,
        oferta.id,
      );
      onOfertaAceptada();
    }

    return OfertaPendienteCard(
      key: ValueKey('oferta_${oferta.id}'),
      oferta: oferta,
      solicitudId: seccion.solicitud.id,
      pedidoDistintivo: seccion.distintivo,
      criterioOrden: criterioOrden,
      onAccepted: clearBadgeAndReload,
      onRejected: clearBadgeAndReload,
    );
  }
}

// ── Modelos internos ──────────────────────────────────────────────────────────

class _Seccion {
  final SolicitudListItem solicitud;
  final List<OfertaOrdenada> ofertas;

  const _Seccion({required this.solicitud, required this.ofertas});

  String get distintivo =>
      pedidoDistintivo(id: solicitud.id, titulo: solicitud.titulo);
}

class _PorPagarStrip extends StatelessWidget {
  final OfertaPendientePagoItem pedido;
  final VoidCallback onPagar;

  const _PorPagarStrip({required this.pedido, required this.onPagar});

  String? _restante() {
    final vence = pedido.fechaVencimientoReserva;
    if (vence == null) return null;
    final falta = vence.difference(DateTime.now());
    if (falta.isNegative) return null;
    final minutos = falta.inMinutes;
    final segundos = falta.inSeconds % 60;
    return '${minutos.toString().padLeft(2, '0')}:'
        '${segundos.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing9),
        AppTheme.scale(context, AppTheme.spacing6),
        AppTheme.scale(context, AppTheme.spacing9),
        0,
      ),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing9)),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radius12),
        border: Border.all(
          color: AppTheme.primaryColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LiveTicker(
                  interval: const Duration(seconds: 1),
                  builder: (_) {
                    final restante = _restante();
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.timer,
                          size: AppTheme.scale(context, AppTheme.icon14),
                          color: AppTheme.primaryColor,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        Text(
                          restante == null
                              ? 'Listo para pagar'
                              : 'Paga en $restante',
                          style: AppTheme.captionStrong.copyWith(
                            color: AppTheme.primaryColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  pedidoDistintivo(
                    id: pedido.solicitudId,
                    titulo: pedido.solicitudTitulo,
                  ),
                  style: AppTheme.labelSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (pedido.nombreProveedor != null)
                  Text(
                    pedido.nombreProveedor!,
                    style: AppTheme.captionStrong,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                Text(
                  '\$${pedido.montoTotal.toStringAsFixed(2)}',
                  style: AppTheme.bodySmall,
                ),
              ],
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          CustomButton(
            text: 'Pagar',
            onPressed: onPagar,
            width: AppTheme.scale(context, 110),
            height: AppTheme.scale(context, 40),
          ),
        ],
      ),
    );
  }
}
