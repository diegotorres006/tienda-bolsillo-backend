import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/screens/buscar_producto_screen.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/solicitud_detalle/solicitud_detalles_tab.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class SolicitudDetalleScreen extends StatefulWidget {
  final int solicitudId;

  const SolicitudDetalleScreen({super.key, required this.solicitudId});

  @override
  State<SolicitudDetalleScreen> createState() => _SolicitudDetalleScreenState();
}

class _SolicitudDetalleScreenState extends State<SolicitudDetalleScreen> {
  late final SolicitudService _solicitudService;

  SolicitudResponse? _solicitud;
  bool _loading = true;
  Object? _error;

  bool _isRepublicandoLoading = false;

  // El cliente se queda leyendo las ofertas recibidas mientras el proveedor
  // manda una nueva o edita una existente (NEW_OFFER/OFFER_UPDATED) — sin
  // esto la lista de ofertas quedaba desactualizada hasta un refresh manual.
  OfertasRefreshSignal? _ofertasSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _solicitudService = SolicitudService();
    _loadSolicitud();
    _ofertasSignal = context.read<OfertasRefreshSignal>()
      ..addListener(_onRemoteEvent);
  }

  void _onRemoteEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _loadSolicitud(silent: _solicitud != null);
    });
  }

  @override
  void dispose() {
    _ofertasSignal?.removeListener(_onRemoteEvent);
    _refreshDebounce?.cancel();
    _solicitudService.dispose();
    super.dispose();
  }

  Future<void> _loadSolicitud({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final solicitud = await _solicitudService.getRequestById(
        widget.solicitudId,
      );
      if (!mounted) return;
      setState(() {
        _solicitud = solicitud;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _reloadData() {
    _loadSolicitud();
  }

  /// Editar solo tiene sentido mientras la solicitud sigue ACTIVA (sin
  /// ofertas aceptadas ni cerrada) -- una vez aceptada, cerrada, cancelada o
  /// expirada, ya no hay nada que gestionar desde acá.
  bool _puedeGestionar(SolicitudResponse solicitud) {
    final session = SessionService();
    final esDuenio =
        session.isClienteFinal && solicitud.clienteId == session.clienteId;
    return esDuenio && solicitud.estado == EstadoSolicitudEnum.activo;
  }

  /// Republicar solo aplica a lo que ya murió: un pedido vencido o que el
  /// propio cliente canceló. El aviso de expiración le promete "en un toque",
  /// así que va como acción directa y no detrás de un menú.
  bool _puedeRepublicar(SolicitudResponse solicitud) {
    final session = SessionService();
    final esDuenio =
        session.isClienteFinal && solicitud.clienteId == session.clienteId;
    return esDuenio &&
        (solicitud.estado == EstadoSolicitudEnum.expirada ||
            solicitud.estado == EstadoSolicitudEnum.cancelada);
  }

  Future<void> _handleRepublicar(SolicitudResponse solicitud) async {
    setState(() => _isRepublicandoLoading = true);
    try {
      await _solicitudService.republicarRequest(solicitud.id);
      if (!mounted) return;
      AppTheme.showSuccessToast(
        context,
        'Tu pedido volvió a publicarse. Avisamos a los negocios cercanos.',
      );
      _reloadData();
    } on SolicitudException catch (e) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppTheme.showErrorToast(context, 'No se pudo republicar el pedido.');
    } finally {
      if (mounted) setState(() => _isRepublicandoLoading = false);
    }
  }

  void _navigateToUpdate(SolicitudResponse solicitud) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BuscarProductoScreen(solicitudEditar: solicitud),
      ),
    ).then((updated) {
      if (updated == true) {
        _reloadData();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AppScaffold(
        title: 'Gestión de Pedido',
        body: AppListSkeleton(),
      );
    }

    if (_error != null) {
      return AppScaffold(title: 'Error', body: _buildErrorState(_error));
    }

    if (_solicitud == null) {
      return const AppScaffold(
        title: 'No encontrado',
        body: Center(child: Text('Pedido no encontrado')),
      );
    }

    final solicitud = _solicitud!;

    return AppScaffold(
      title: 'Gestión de Pedido',
      // Cancelar se movió a la tarjeta de "Mis Pedidos" (mis_pedidos_
      // screen.dart) para no obligar a entrar acá solo para eso -- este
      // botón sigue siendo el único motivo para abrir esta pantalla.
      actions: _puedeGestionar(solicitud)
          ? [
              IconButton(
                icon: const Icon(LucideIcons.pencil),
                tooltip: 'Editar',
                onPressed: () => _navigateToUpdate(solicitud),
              ),
            ]
          : null,
      primaryAction: _puedeRepublicar(solicitud)
          ? CustomButton(
              text: 'Volver a publicar',
              onPressed: () => _handleRepublicar(solicitud),
              isLoading: _isRepublicandoLoading,
              height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
            )
          : null,
      body: SolicitudDetallesTab(
        solicitud: solicitud,
        solicitudService: _solicitudService,
        formatTimeAgo: _formatTimeAgo,
        formatTimeRemaining: _formatTimeRemaining,
      ),
    );
  }

  Widget _buildErrorState(Object? error) {
    var errorMessage = 'Error al cargar pedido';
    if (error is SolicitudException) {
      errorMessage = error.message;
    }

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            LucideIcons.circleAlert,
            color: AppTheme.primaryColor,
            size: AppTheme.icon48,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
          Text(
            errorMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppTheme.textSecondary,
              fontSize: AppTheme.scaleText(context, 16),
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
          ElevatedButton.icon(
            onPressed: _reloadData,
            icon: const Icon(LucideIcons.refreshCw),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }

  String _formatTimeAgo(DateTime date) {
    final difference = DateTime.now().difference(date);
    if (difference.inDays > 30) {
      return '${(difference.inDays / 30).floor()} meses';
    }
    if (difference.inDays > 0) {
      return '${difference.inDays} días';
    }
    if (difference.inHours > 0) {
      return '${difference.inHours} horas';
    }
    if (difference.inMinutes > 0) {
      return '${difference.inMinutes} min';
    }
    return 'Ahora';
  }

  String _formatTimeRemaining(DateTime fechaExpiracion) {
    final difference = fechaExpiracion.difference(DateTime.now());
    if (difference.isNegative) {
      return 'Expirada';
    }
    if (difference.inDays > 0) {
      return '${difference.inDays} ${difference.inDays == 1 ? 'día' : 'días'}';
    }
    if (difference.inHours > 0) {
      return '${difference.inHours} '
          '${difference.inHours == 1 ? 'hora' : 'horas'}';
    }
    return '${difference.inMinutes} min';
  }
}

// ── Skeleton animado para carga del detalle ────────────────────────────────────

class _SolicitudDetalleSkeleton extends StatefulWidget {
  const _SolicitudDetalleSkeleton();

  @override
  State<_SolicitudDetalleSkeleton> createState() =>
      _SolicitudDetalleSkeletonState();
}

class _SolicitudDetalleSkeletonState extends State<_SolicitudDetalleSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = Tween<double>(
      begin: 0.25,
      end: 0.55,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final op = _anim.value;
        return SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                height: AppTheme.scale(context, 200),
                color: AppTheme.textSecondary.withValues(alpha: op * 0.5),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),

              Container(
                width: double.infinity,
                color: AppTheme.white,
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing14),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _SBone(w: 52, h: 20, op: op),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        _SBone(w: 64, h: 20, op: op),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _SBone(w: double.infinity, h: 18, op: op),
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing12),
                        ),
                        _SBone(w: 70, h: 12, op: op * 0.7),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing10),
                    ),
                    Divider(height: 1, color: AppTheme.surfaceSubtle),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing10),
                    ),
                    _SBone(w: double.infinity, h: 13, op: op * 0.7),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    _SBone(w: double.infinity, h: 13, op: op * 0.7),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    _SBone(w: 200, h: 13, op: op * 0.7),
                  ],
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),

              Container(
                width: double.infinity,
                color: AppTheme.white,
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing14),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SBone(w: 60, h: 11, op: op * 0.5),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    _buildMetaRow(op),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing10),
                    ),
                    _buildMetaRow(op),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing10),
                    ),
                    _buildMetaRow(op),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMetaRow(double op) {
    return Row(
      children: [
        _SBone(w: 16, h: 16, op: op * 0.4),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
        _SBone(w: 100, h: 13, op: op * 0.6),
        const Spacer(),
        _SBone(w: 70, h: 13, op: op * 0.8),
      ],
    );
  }
}

class _SBone extends StatelessWidget {
  final double w;
  final double h;
  final double op;

  const _SBone({required this.w, required this.h, required this.op});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: w == double.infinity ? null : w,
      height: h,
      decoration: BoxDecoration(
        color: AppTheme.textSecondary.withValues(alpha: op),
        borderRadius: BorderRadius.circular(AppTheme.radius4),
      ),
    );
  }
}
