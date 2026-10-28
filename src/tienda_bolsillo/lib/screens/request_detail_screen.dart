import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/models/cliente_model.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/image_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/crear_oferta_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/service/cuenta_service.dart';
import 'package:tienda_bolsillo/widgets/cuenta/cuenta_form_sheet.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class RequestDetailScreen extends StatefulWidget {
  final SolicitudListItem solicitud;
  final OfertaListItem? existingOffer;
  final EstadoTransaccion? transaccionEstado;

  const RequestDetailScreen({
    super.key,
    required this.solicitud,
    this.existingOffer,
    this.transaccionEstado,
  });

  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  bool _isLoadingDetail = true;
  bool _isLoadingCliente = true;
  bool _isLoadingOfertaDetail = false;
  String? _error;

  SolicitudResponse? _solicitudDetail;
  ClientePublicResponse? _cliente;
  List<String> _fotosDetalle = [];
  Uint8List? _clienteImageBytes;
  OfertaResponse? _ofertaDetail;
  TransaccionResponse? _transaccion;
  OfertaListItem? _discoveredOffer;

  OfertaListItem? get _effectiveOffer =>
      widget.existingOffer ?? _discoveredOffer;

  late final SolicitudService _solicitudService;
  late final ClienteService _clienteService;
  late final ImageService _imageService;
  late final OfertaService _ofertaService;
  late final TransaccionService _transaccionService;

  // El proveedor puede quedarse viendo esta pantalla mientras el cliente
  // actualiza la solicitud -- sin esto, esos cambios no se reflejaban hasta un refresh.
  PedidosRefreshSignal? _pedidosSignal;
  PagosRefreshSignal? _pagosSignal;
  EntregasRefreshSignal? _entregasSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _solicitudService = SolicitudService();
    _clienteService = ClienteService();
    _imageService = ImageService();
    _ofertaService = OfertaService();
    _transaccionService = TransaccionService();
    _loadData();
    _pedidosSignal = context.read<PedidosRefreshSignal>()
      ..addListener(_onRemoteEvent);
    _pagosSignal = context.read<PagosRefreshSignal>()
      ..addListener(_onRemoteEvent);
    _entregasSignal = context.read<EntregasRefreshSignal>()
      ..addListener(_onRemoteEvent);
  }

  void _onRemoteEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _loadData(silent: _solicitudDetail != null);
    });
  }

  @override
  void dispose() {
    _pedidosSignal?.removeListener(_onRemoteEvent);
    _pagosSignal?.removeListener(_onRemoteEvent);
    _entregasSignal?.removeListener(_onRemoteEvent);
    _refreshDebounce?.cancel();
    _solicitudService.dispose();
    _clienteService.dispose();
    _imageService.dispose();
    _ofertaService.dispose();
    _transaccionService.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false}) async {
    await Future.wait([
      _loadSolicitudDetail(silent: silent),
      if (widget.existingOffer != null) _loadOfertaDetail(silent: silent),
      if (widget.existingOffer != null) _loadTransaccion(),
      if (widget.existingOffer == null) _discoverExistingOffer(silent: silent),
    ]);
  }

  Future<void> _discoverExistingOffer({bool silent = false}) async {
    try {
      final result = await _ofertaService.getMyOffers(
        solicitudId: widget.solicitud.id,
        limit: 1,
      );
      if (!mounted) return;
      if (result.items.isNotEmpty) {
        final found = result.items.first;
        setState(() => _discoveredOffer = found);
        await Future.wait([
          _loadOfertaDetailFor(found.id, silent: silent),
          _loadTransaccionFor(found.id),
        ]);
      }
    } catch (_) {}
  }

  Future<void> _loadOfertaDetailFor(int offerId, {bool silent = false}) async {
    if (!silent) setState(() => _isLoadingOfertaDetail = true);
    try {
      final detail = await _ofertaService.getOfferById(offerId);
      if (!mounted) return;
      setState(() {
        _ofertaDetail = detail;
        _isLoadingOfertaDetail = false;
      });
    } catch (_) {
      if (!mounted || silent) return;
      setState(() => _isLoadingOfertaDetail = false);
    }
  }

  Future<void> _loadTransaccionFor(int offerId) async {
    try {
      final tx = await _transaccionService.getTransaccionByOrden(offerId);
      if (!mounted) return;
      setState(() => _transaccion = tx);
    } on TransaccionException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 404) setState(() => _transaccion = null);
    } catch (_) {
      if (mounted) setState(() => _transaccion = null);
    }
  }

  Future<void> _loadSolicitudDetail({bool silent = false}) async {
    try {
      final detail = await _solicitudService.getRequestById(
        widget.solicitud.id,
      );
      if (!mounted) return;
      setState(() {
        _solicitudDetail = detail;
        _isLoadingDetail = false;
      });
      if (_fotos.isEmpty) {
        setState(() => _fotosDetalle = _idsDe(detail));
      }
      _loadCliente(detail.clienteId);
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = AppErrorMessages.fromException(e);
        _isLoadingDetail = false;
      });
    }
  }

  Future<void> _loadOfertaDetail({bool silent = false}) async {
    final offerId = widget.existingOffer?.id;
    if (offerId == null) return;
    await _loadOfertaDetailFor(offerId, silent: silent);
  }

  Future<void> _loadTransaccion() async {
    final offerId = widget.existingOffer?.id;
    if (offerId == null) return;
    await _loadTransaccionFor(offerId);
  }

  Future<void> _loadCliente(int clienteId) async {
    try {
      final cliente = await _clienteService.getCustomerById(clienteId);
      if (!mounted) return;
      setState(() {
        _cliente = cliente;
        _isLoadingCliente = false;
      });
      if (cliente.fotoPerfilId != null) {
        _loadClienteImage(cliente.fotoPerfilId!);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingCliente = false);
    }
  }

  Future<void> _loadClienteImage(String imageId) async {
    try {
      final bytes = await _imageService.getImageBytes(imageId);
      if (!mounted) return;
      setState(() => _clienteImageBytes = bytes);
    } catch (_) {}
  }

  /// Pedidos anteriores a la multi-imagen solo traen la portada, así que se
  /// cae a `imagenId` cuando la lista viene vacía.
  List<String> _idsDe(dynamic solicitud) {
    final ids = solicitud.imagenesIds as List<String>;
    if (ids.isNotEmpty) return ids;
    final portada = solicitud.imagenId as String?;
    return [if (portada != null) portada];
  }

  List<String> get _fotos =>
      _fotosDetalle.isNotEmpty ? _fotosDetalle : _idsDe(widget.solicitud);

  void _navigateToCrearOferta() async {
    if (_solicitudDetail == null) return;

    final session = SessionService();
    if (session.isProveedor) {
      // Validar si tiene cuenta bancaria antes de permitir ofertar
      final cuentaService = CuentaService();
      try {
        final cuentas = await cuentaService.getCuentasByUsuario(
          session.userId!,
        );
        if (cuentas.isEmpty) {
          if (!mounted) return;
          final confirm = await AppDialog.confirm(
            context,
            title: 'Cuenta bancaria requerida',
            message:
                'Para realizar ofertas, primero debes registrar una cuenta bancaria donde recibirás tus pagos.',
            confirmLabel: 'Registrar ahora',
          );
          if (confirm == true && mounted) {
            final saved = await CuentaFormSheet.show(context);
            if (saved != true) {
              return; // No guardó la cuenta, no permitimos seguir
            }
          } else {
            return;
          }
        }
      } catch (e) {
        debugPrint('Error validando cuenta bancaria: $e');
      } finally {
        cuentaService.dispose();
      }
    }

    if (!mounted) return;
    // rootNavigator: true — esta pantalla cubre toda la app, para que no
    // queden dos barras superpuestas.
    final result = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => CrearOfertaScreen(solicitudId: _solicitudDetail!.id),
      ),
    );
    if (result == true && mounted) {
      setState(() {
        _discoveredOffer = null;
        _ofertaDetail = null;
        _transaccion = null;
      });
      await _discoverExistingOffer();
      if (mounted) {
        AppTheme.showSuccessToast(
          context,
          'Oferta enviada. El cliente ya puede verla.',
        );
      }
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Pedido recibido'),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _error != null ? _buildErrorState() : _buildContent(),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon56,
              color: AppTheme.errorColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.overlayStrong,
                fontSize: AppTheme.scaleText(context, 15),
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
            ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  _error = null;
                  _isLoadingDetail = true;
                  _isLoadingCliente = true;
                });
                _loadData();
              },
              icon: const Icon(LucideIcons.refreshCw),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    final oferta = _effectiveOffer;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildImageHeader(),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

                if (oferta != null) ...[
                  _buildFlowStepper(oferta),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                ],

                _buildMainInfoSection(),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

                Builder(
                  builder: (_) {
                    final km =
                        _ofertaDetail?.distanciaConduccionKm ??
                        _effectiveOffer?.distanciaConduccionKm;
                    final modo =
                        _ofertaDetail?.modoCalculoDistancia ??
                        _effectiveOffer?.modoCalculoDistancia;
                    if (km == null) return const SizedBox.shrink();
                    return Column(
                      children: [
                        _buildDistanciaSection(km, modo),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                      ],
                    );
                  },
                ),

                if (_solicitudDetail != null)
                  _buildDireccionSection(_solicitudDetail!),
                if (_solicitudDetail != null)
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

                if (oferta != null) ...[
                  _buildExpandable(
                    icon: LucideIcons.receiptText,
                    label: 'Resumen del pedido',
                    child: _buildOrderContent(oferta),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

                  _buildExpandable(
                    icon: LucideIcons.truck,
                    label: 'Método de entrega',
                    child: _buildDeliveryContent(oferta),
                  ),
                ],

                SizedBox(height: AppTheme.scale(context, 32)),
              ],
            ),
          ),
        ),
        _buildBottomBar(),
      ],
    );
  }

  // ── Imagen cabecera ──────────────────────────────────────────────────────

  Widget _buildImageHeader() {
    return Hero(
      tag: 'image-${widget.solicitud.id}',
      child: Container(
        width: double.infinity,
        color: AppTheme.white,
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius8),
          child: ImageCarousel(
            imagenIds: _fotos,
            fetch: _solicitudService.getRequestImageBytes,
            height: 200,
          ),
        ),
      ),
    );
  }

  // ── Sección principal: título + cliente + meta ───────────────────────────

  Widget _buildMainInfoSection() {
    final sol = widget.solicitud;
    final detail = _solicitudDetail;

    return Container(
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  detail?.titulo ?? sol.titulo,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 18),
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                    height: 1.3,
                  ),
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
              Padding(
                padding: EdgeInsets.only(
                  top: AppTheme.scale(context, AppTheme.spacing3),
                ),
                child: Text(
                  _formatDate(sol.createdAt),
                  style: AppTheme.caption,
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

          Text(
            detail?.descripcion ?? sol.descripcion,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 14),
              color: AppTheme.overlayStrong,
              height: 1.55,
            ),
          ),

          SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),
          Divider(height: 1, color: AppTheme.surfaceSubtle),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (_isLoadingCliente)
                Row(
                  children: [
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing14),
                      height: AppTheme.scale(context, AppTheme.spacing14),
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.primaryColor,
                      ),
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                    Text(
                      'Cargando...',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 14),
                        color: AppTheme.overlayStrong,
                      ),
                    ),
                  ],
                )
              else
                Expanded(
                  child: Row(
                    children: [
                      UserAvatar(
                        initials: _cliente?.inicial ?? 'C',
                        imageBytes: _clienteImageBytes,
                        radius: AppTheme.scale(context, 15),
                      ),
                      SizedBox(
                        width: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      Flexible(
                        child: Text(
                          _cliente?.nombreCompleto ?? 'Cliente',
                          style: AppTheme.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_cliente?.isActivo == true) ...[
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        Icon(
                          LucideIcons.badgeCheck,
                          size: AppTheme.icon13,
                          color: AppTheme.secondaryColor,
                        ),
                      ],
                    ],
                  ),
                ),

              Row(
                children: [
                  if (detail?.fechaExpiracion != null) ...[
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing10),
                    ),
                    const Icon(
                      LucideIcons.calendarDays,
                      size: AppTheme.icon13,
                      color: AppTheme.overlayStrong,
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing3)),
                    Text(
                      _formatDate(detail!.fechaExpiracion!),
                      style: AppTheme.caption,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Stepper horizontal de progreso ──────────────────────────────────────────

  Widget _buildFlowStepper(OfertaListItem oferta) {
    final txEstado = _transaccion?.estado ?? widget.transaccionEstado;
    final isAnulada = txEstado == EstadoTransaccion.anulada;

    final entregaStatus = _transaccion?.entrega?.status;

    // No solo "aceptada": si ya se validó el pago o se confirmó la entrega,
    // la oferta avanza a EN_PROCESO/COMPLETADA y deja de cumplir estaAceptada.
    final ofertaYaFueAceptada =
        oferta.estado == EstadoOfertaEnum.aceptada ||
        oferta.estado == EstadoOfertaEnum.enProceso ||
        oferta.estado == EstadoOfertaEnum.completada;

    final int currentStep;
    if (!ofertaYaFueAceptada) {
      currentStep = 0;
    } else if (txEstado == null) {
      currentStep = 1;
    } else if (txEstado == EstadoTransaccion.pendiente || isAnulada) {
      currentStep = 2;
    } else if (entregaStatus == DeliveryStatus.completed) {
      currentStep = 4;
    } else {
      currentStep = 3; // validada → en entrega
    }

    const labels = ['Oferta', 'Aceptada', 'Pago', 'Entrega', 'Cerrado'];

    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < labels.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: AppTheme.scale(context, AppTheme.spacing9),
                  ),
                  child: Container(
                    height: 2,
                    color: i <= currentStep
                        ? AppTheme.primaryColor
                        : AppTheme.border,
                  ),
                ),
              ),
            _buildStepNode(i, currentStep, labels[i], isAnulada),
          ],
        ],
      ),
    );
  }

  Widget _buildStepNode(int idx, int current, String label, bool isAnulada) {
    final isDone = idx < current;
    final isCurrent = idx == current;
    final isError = isCurrent && idx == 2 && isAnulada;

    final Color color;
    if (isError) {
      color = AppTheme.errorColor;
    } else if (isDone || isCurrent) {
      color = AppTheme.primaryColor;
    } else {
      color = AppTheme.border;
    }

    final Widget dotInner;
    if (isDone) {
      dotInner = Icon(
        LucideIcons.check,
        size: AppTheme.scale(context, 9),
        color: AppTheme.white,
      );
    } else if (isCurrent) {
      dotInner = Container(
        width: AppTheme.scale(context, AppTheme.spacing5),
        height: AppTheme.scale(context, AppTheme.spacing5),
        decoration: const BoxDecoration(
          color: AppTheme.white,
          shape: BoxShape.circle,
        ),
      );
    } else {
      dotInner = const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: AppTheme.scale(context, 18),
          height: AppTheme.scale(context, 18),
          decoration: BoxDecoration(
            color: (isDone || isCurrent) ? color : AppTheme.white,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 1.5),
          ),
          child: Center(child: dotInner),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 9),
            fontWeight: (isDone || isCurrent)
                ? FontWeight.w700
                : FontWeight.w400,
            color: isError
                ? AppTheme.errorColor
                : (isDone || isCurrent)
                ? AppTheme.primaryColor
                : AppTheme.textTertiary,
          ),
        ),
      ],
    );
  }

  // ── Sección expandible ───────────────────────────────────────────────────

  Widget _buildExpandable({
    required IconData icon,
    required String label,
    required Widget child,
    bool initiallyExpanded = true,
  }) {
    return Material(
      color: AppTheme.white,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing2),
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing2),
          ),
          childrenPadding: EdgeInsets.zero,
          collapsedIconColor: AppTheme.overlayStrong,
          iconColor: AppTheme.overlayStrong,
          leading: Icon(
            icon,
            size: AppTheme.icon18,
            color: AppTheme.overlayStrong,
          ),
          title: Text(label, style: AppTheme.labelSmall),
          children: [
            Divider(height: 1, color: AppTheme.surfaceSubtle),
            child,
          ],
        ),
      ),
    );
  }

  // ── Contenido: resumen del pedido ────────────────────────────────────────

  Widget _buildOrderContent(OfertaListItem oferta) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (oferta.descripcion.isNotEmpty) ...[
            Text(
              oferta.descripcion,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 14),
                color: AppTheme.textPrimary,
                height: 1.5,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            Divider(height: 1, color: AppTheme.surfaceSubtle),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          ],

          if (_isLoadingOfertaDetail)
            Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: AppTheme.scale(context, AppTheme.spacing16),
                ),
                child: SizedBox(
                  width: AppTheme.scale(context, 18),
                  height: AppTheme.scale(context, 18),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ),
            )
          else if (_ofertaDetail?.detalles.isNotEmpty == true) ...[
            for (int i = 0; i < _ofertaDetail!.detalles.length; i++) ...[
              _buildProductRow(_ofertaDetail!.detalles[i]),
              if (i < _ofertaDetail!.detalles.length - 1)
                Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: AppTheme.scale(context, AppTheme.spacing8),
                  ),
                  child: Divider(height: 1, color: AppTheme.surfaceSubtle),
                )
              else
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            ],
            Divider(height: 1, color: AppTheme.border),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          ] else
            Padding(
              padding: EdgeInsets.only(
                bottom: AppTheme.scale(context, AppTheme.spacing8),
              ),
              child: Text(
                'Sin detalle de productos',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.overlayStrong,
                ),
              ),
            ),

          Row(
            children: [
              Text(
                'Subtotal',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '\$${oferta.subtotalProductos.toStringAsFixed(2)}',
                style: AppTheme.label,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProductRow(DetalleOferta d) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.nombreProducto ?? '', style: AppTheme.label),
              Text(
                '${d.cantidad ?? 0} unidad${(d.cantidad ?? 0) != 1 ? "es" : ""}',
                style: AppTheme.caption,
              ),
            ],
          ),
        ),
        Text(
          '\$${(d.subtotalLinea ?? 0).toStringAsFixed(2)}',
          style: AppTheme.label,
        ),
      ],
    );
  }

  // ── Contenido: método de entrega ─────────────────────────────────────────

  Widget _buildDeliveryContent(OfertaListItem oferta) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Column(
        children: [
          if (oferta.logistica.ofreceRetiroTienda)
            _buildDeliveryRow(
              icon: LucideIcons.store,
              label: 'Retiro en el local',
              sub: null,
              price: 'Gratis',
              selected:
                  (oferta.tipoEntregaSeleccionado ==
                      TipoEntregaOfertaEnum.retiroTienda) &&
                  oferta.estaAceptada,
            ),
          if (oferta.logistica.ofreceRetiroTienda &&
              oferta.logistica.ofreceEnvioDomicilio)
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: AppTheme.scale(context, AppTheme.spacing6),
              ),
              child: Divider(height: 1, color: AppTheme.surfaceSubtle),
            ),
          if (oferta.logistica.ofreceEnvioDomicilio)
            _buildDeliveryRow(
              icon: LucideIcons.bike,
              label: 'Envío a domicilio',
              sub:
                  oferta.logistica.envioDomicilio?.tiempoEstimadoMinutos != null
                  ? 'Aprox. ${_formatEta(oferta.logistica.envioDomicilio!.tiempoEstimadoMinutos!)}'
                  : null,
              price: oferta.logistica.envioDomicilio!.recargo == 0
                  ? 'Gratis'
                  : '+\$${oferta.logistica.envioDomicilio!.recargo.toStringAsFixed(2)}',
              selected:
                  (oferta.tipoEntregaSeleccionado ==
                      TipoEntregaOfertaEnum.envioDomicilio) &&
                  oferta.estaAceptada,
            ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          Divider(height: 1, color: AppTheme.border),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          Row(
            children: [
              Text(
                'Total',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 15),
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    oferta.estaAceptada
                        ? '\$${oferta.montoMostrado.toStringAsFixed(2)}'
                        : 'Desde \$${oferta.totalMinimo.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 18),
                      fontWeight: FontWeight.w800,
                      color: oferta.estaAceptada
                          ? AppTheme.successColor
                          : AppTheme.textPrimary,
                    ),
                  ),
                  if (!oferta.estaAceptada)
                    Text('pendiente de aceptar', style: AppTheme.caption),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeliveryRow({
    required IconData icon,
    required String label,
    required String? sub,
    required String price,
    required bool selected,
  }) {
    final isGratis = price == 'Gratis';
    return Row(
      children: [
        Icon(
          selected ? LucideIcons.circleDot : LucideIcons.circle,
          size: AppTheme.icon15,
          color: selected ? AppTheme.successColor : AppTheme.overlayFaint,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
        Icon(icon, size: AppTheme.icon15, color: AppTheme.overlayStrong),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? AppTheme.successColor
                      : AppTheme.textPrimary,
                ),
              ),
              if (sub != null) Text(sub, style: AppTheme.caption),
            ],
          ),
        ),
        Text(
          price,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            fontWeight: FontWeight.w600,
            color: isGratis ? AppTheme.successColor : AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }

  // ── Sección: distancia al cliente ────────────────────────────────────────

  Widget _buildDistanciaSection(double distancia, String? modo) {
    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Row(
        children: [
          Icon(
            modo == 'google_driving' ? LucideIcons.car : LucideIcons.ruler,
            size: AppTheme.icon16,
            color: AppTheme.primaryColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
          Text(
            distancia < 1
                ? '${(distancia * 1000).toStringAsFixed(0)} m desde tu local'
                : '${distancia.toStringAsFixed(1)} km desde tu local',
            style: AppTheme.labelSmall,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            modo == 'google_driving' ? 'por carretera' : 'aprox.',
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              color: AppTheme.overlayMedium,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  // ── Sección: dirección de entrega del cliente ────────────────────────────

  Widget _buildDireccionSection(SolicitudResponse detail) {
    final dir = detail.direccionEntrega;
    final oferta = _effectiveOffer;
    final ofreceEnvio = oferta?.logistica.ofreceEnvioDomicilio ?? false;

    if (dir == null && !ofreceEnvio) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing8),
        AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                LucideIcons.house,
                size: AppTheme.icon18,
                color: dir != null
                    ? AppTheme.primaryColor
                    : AppTheme.warningColor,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
              Expanded(
                child: dir != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Dirección de entrega del cliente',
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing4),
                          ),
                          Text(
                            [
                              dir.descripcionCorta,
                              if ((dir.numeroCasa ?? '').isNotEmpty)
                                'N° ${dir.numeroCasa}',
                            ].join(', '),
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 13),
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          if (dir.parroquiaNombre.isNotEmpty ||
                              dir.cantonNombre.isNotEmpty)
                            Padding(
                              padding: EdgeInsets.only(
                                top: AppTheme.scale(context, 1),
                              ),
                              child: Text(
                                [
                                  if (dir.parroquiaNombre.isNotEmpty)
                                    dir.parroquiaNombre,
                                  if (dir.cantonNombre.isNotEmpty)
                                    dir.cantonNombre,
                                  if (dir.provinciaNombre.isNotEmpty)
                                    dir.provinciaNombre,
                                ].join(', '),
                                style: AppTheme.caption,
                              ),
                            ),
                          if (dir.referencia.isNotEmpty)
                            Padding(
                              padding: EdgeInsets.only(
                                top: AppTheme.scale(context, 1),
                              ),
                              child: Text(
                                'Ref: ${dir.referencia}',
                                style: AppTheme.caption,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sin dirección de entrega',
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              fontWeight: FontWeight.w600,
                              color: AppTheme.warningColor,
                            ),
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing2),
                          ),
                          Text(
                            'El cliente no tiene dirección registrada. Si selecciona envío a domicilio, deberá agregarla.',
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              color: AppTheme.overlayStrong,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
              ),
              if (dir != null)
                IconButton(
                  icon: const Icon(LucideIcons.copy, size: AppTheme.icon18),
                  color: AppTheme.textSecondary,
                  tooltip: 'Copiar dirección',
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    final lines = <String>[
                      dir.descripcionCorta,
                      if ((dir.numeroCasa ?? '').isNotEmpty)
                        'N° ${dir.numeroCasa}',
                      if (dir.parroquiaNombre.isNotEmpty)
                        '${dir.parroquiaNombre}, ${dir.cantonNombre}, ${dir.provinciaNombre}'
                      else if (dir.cantonNombre.isNotEmpty)
                        '${dir.cantonNombre}, ${dir.provinciaNombre}',
                      if (dir.referencia.isNotEmpty)
                        'Referencia: ${dir.referencia}',
                    ];
                    Clipboard.setData(ClipboardData(text: lines.join('\n')));
                    AppDialog.success(
                      context,
                      title: 'Copiado',
                      message: 'Dirección copiada al portapapeles',
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final oferta = _effectiveOffer;
    final tx = _transaccion;
    final txId = tx?.id;
    final isProveedor = SessionService().isProveedor;

    return Container(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing24),
      ),
      decoration: BoxDecoration(
        color: AppTheme.white,
        boxShadow: [
          BoxShadow(
            color: AppTheme.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Validar comprobante: oferta aceptada + pago pendiente. También
            // cubre `anulada` (proveedor rechazó, espera reenvío del cliente).
            if (isProveedor &&
                txId != null &&
                (tx!.estado == EstadoTransaccion.pendiente ||
                    tx.estado == EstadoTransaccion.anulada)) ...[
              CustomButton(
                text: tx.estado == EstadoTransaccion.anulada
                    ? 'Ver estado del pago'
                    : 'Ver comprobante',
                customColor: AppTheme.warningColor,
                height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
                leadingIcon: const Icon(
                  LucideIcons.receiptText,
                  size: AppTheme.icon18,
                  color: AppTheme.white,
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EntregaDetalleScreen(transaccionId: txId),
                  ),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ],

            // Gestionar entrega: pago ya validado
            if (isProveedor &&
                txId != null &&
                tx!.estado == EstadoTransaccion.validada) ...[
              CustomButton(
                text: 'Gestionar entrega',
                height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
                leadingIcon: const Icon(
                  LucideIcons.truck,
                  size: AppTheme.icon18,
                  color: AppTheme.white,
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EntregaDetalleScreen(transaccionId: txId),
                  ),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ],

            if (oferta == null)
              Visibility(
                visible: isProveedor,
                child: CustomButton(
                  text: 'Ofertar',
                  onPressed: _isLoadingDetail ? null : _navigateToCrearOferta,
                  isLoading: _isLoadingDetail,
                  variant: ButtonVariant.primary,
                  customColor: AppTheme.primaryColor,
                  height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  String _formatDate(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

  String _formatEta(int minutos) {
    if (minutos < 60) return '$minutos min';
    final h = minutos ~/ 60;
    final m = minutos % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}min';
  }
}
