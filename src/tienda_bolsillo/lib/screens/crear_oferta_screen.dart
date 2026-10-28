import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/utils/document_validation_utils.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tienda_bolsillo/service/app_config_service.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/oferta_model.dart';
import 'package:tienda_bolsillo/models/proveedor_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/screens/cuentas_usuario_screen.dart';
import 'package:tienda_bolsillo/screens/verificar_identidad_negocio_screen.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/pedidos_refresh_signal.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/widgets/agregar_producto_form.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/icon_badge.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/models/store_member_model.dart';
import 'package:tienda_bolsillo/service/store_member_service.dart';
import 'package:tienda_bolsillo/service/traspaso_service.dart';
import 'package:tienda_bolsillo/widgets/lista_productos_oferta.dart';
import 'package:tienda_bolsillo/widgets/solicitud_detalle/notas_internas_sheet.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _EvidenciaFoco { ninguna, foto, pdf, descripcion }

class CrearOfertaScreen extends StatefulWidget {
  final int solicitudId;
  final int? ofertaId;

  const CrearOfertaScreen({
    super.key,
    required this.solicitudId,
    this.ofertaId,
  });

  @override
  State<CrearOfertaScreen> createState() => _CrearOfertaScreenState();
}

class _CrearOfertaScreenState extends State<CrearOfertaScreen> {
  final List<ProductoOferta> _productosOferta = [];
  final TextEditingController _mensajeController = TextEditingController();
  final TextEditingController _domicilioEtaHorasController =
      TextEditingController();
  final TextEditingController _domicilioEtaMinutosController =
      TextEditingController();
  final TextEditingController _retiroEtaHorasController =
      TextEditingController();
  final TextEditingController _retiroEtaMinutosController =
      TextEditingController();
  final TextEditingController _costoEnvioController = TextEditingController();
  final TextEditingController _precioTotalController = TextEditingController();
  final _logisticsFormKey = GlobalKey<FormState>();

  OfferReadiness? _readiness;
  DistanciaEstimada? _distanciaEstimada;
  String? _errorGeneral;
  bool _productosError = false;

  final List<CompressedImage> _fotos = [];
  int _maxFotos = 5;
  bool _tieneImagenExistente = false;

  /// Ids de las fotos ya guardadas en la oferta (modo edición), para pedirlas
  /// una por una al backend en la vista a pantalla completa.
  List<String> _imagenesExistentesIds = [];
  final PageController _fotoPageController = PageController();
  int _fotoActualIndex = 0;

  /// Evidencia alternativa a la foto: proforma en PDF y/o descripción
  /// libre. Los tres mecanismos son acumulables, no excluyentes.
  Uint8List? _proformaPdfBytes;
  String? _proformaPdfNombre;
  bool _tieneProformaExistente = false;
  Future<String>? _pdfPathFuture;

  _EvidenciaFoco _evidenciaFoco = _EvidenciaFoco.ninguna;
  final TextEditingController _descripcionEvidenciaController =
      TextEditingController();
  bool _ofreceRetiroTienda = false;
  bool _ofreceEnvioDomicilio = false;
  bool _aceptaPagoLocal = false;
  bool _aceptaTransferencia = false;
  bool _modoExpress = true;
  Timer? _countdownTimer;

  static const List<int> _etaPresetsMinutos = [15, 30, 60];
  int? _retiroEtaPresetMinutos;
  bool _retiroEtaCustom = false;
  int? _domicilioEtaPresetMinutos;
  bool _domicilioEtaCustom = false;

  /// Cuando se ofrecen ambos métodos de entrega, cuál tarjeta de detalle
  /// queda expandida -- la otra se colapsa a un resumen de una línea.
  String? _metodoEntregaExpandido;

  // Snapshot for change detection in edit mode
  List<ProductoOferta>? _initialProductos;
  bool _initialOfreceRetiroTienda = true;
  bool _initialOfreceEnvioDomicilio = false;
  bool _initialAceptaPagoLocal = false;
  bool _initialAceptaTransferencia = true;
  int? _initialDomicilioEtaMin;
  int? _initialRetiroEtaMin;
  String _initialCostoEnvio = '';
  String _initialMensaje = '';
  bool _initialTieneImagenExistente = false;
  double _initialEfectivoSubtotal = 0;
  bool _initialTieneProforma = false;
  String _initialDescripcionEvidencia = '';

  bool get _tieneFoto => _fotos.isNotEmpty || _tieneImagenExistente;
  bool get _tieneProforma =>
      _proformaPdfBytes != null || _tieneProformaExistente;
  bool get _tieneDescripcionEvidencia =>
      _descripcionEvidenciaController.text.trim().isNotEmpty;

  bool get _tieneEvidencia =>
      _tieneFoto || _tieneProforma || _tieneDescripcionEvidencia;

  List<String> _fotosSolicitud = [];

  bool get _isEditMode => widget.ofertaId != null;

  bool _isLoadingProveedor = true;
  bool _isLoadingSolicitud = true;
  bool _isSending = false;

  ProveedorResponse? _proveedor;
  int? _selectedLocalId;
  SolicitudResponse? _solicitudDetail;

  /// "Notas" y "Trasladar" solo tienen sentido con más de un local -- para
  /// uno solo son ruido. Arranca en `false` (oculto) hasta confirmarlo.
  bool _tieneSucursales = false;

  late final OfertaService _ofertaService;
  late final ProveedorService _proveedorService;
  late final SolicitudService _solicitudService;
  late final StoreMemberService _storeMemberService;

  @override
  void initState() {
    super.initState();
    _ofertaService = OfertaService();
    _proveedorService = ProveedorService();
    _solicitudService = SolicitudService();
    _storeMemberService = StoreMemberService();
    _domicilioEtaHorasController.addListener(_handleLogisticsInputChanged);
    _domicilioEtaMinutosController.addListener(_handleLogisticsInputChanged);
    _retiroEtaHorasController.addListener(_handleLogisticsInputChanged);
    _retiroEtaMinutosController.addListener(_handleLogisticsInputChanged);
    _costoEnvioController.addListener(_handleLogisticsInputChanged);
    _precioTotalController.addListener(_onPrecioTotalChanged);
    _modoExpress = !_isEditMode;
    _countdownTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _solicitudDetail?.fechaExpiracion != null) {
        setState(() {});
      }
    });
    _loadData();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _domicilioEtaHorasController.removeListener(_handleLogisticsInputChanged);
    _domicilioEtaMinutosController.removeListener(_handleLogisticsInputChanged);
    _retiroEtaHorasController.removeListener(_handleLogisticsInputChanged);
    _retiroEtaMinutosController.removeListener(_handleLogisticsInputChanged);
    _costoEnvioController.removeListener(_handleLogisticsInputChanged);
    _mensajeController.dispose();
    _descripcionEvidenciaController.dispose();
    _fotoPageController.dispose();
    _domicilioEtaHorasController.dispose();
    _domicilioEtaMinutosController.dispose();
    _retiroEtaHorasController.dispose();
    _retiroEtaMinutosController.dispose();
    _costoEnvioController.dispose();
    _precioTotalController.removeListener(_onPrecioTotalChanged);
    _precioTotalController.dispose();
    _ofertaService.dispose();
    _proveedorService.dispose();
    _solicitudService.dispose();
    _storeMemberService.dispose();
    super.dispose();
  }

  void _handleLogisticsInputChanged() {
    if (!mounted) return;
    _updateState(() {});
  }

  void _onPrecioTotalChanged() {
    if (!mounted) return;
    _updateState(() {});
  }

  Future<void> _loadData() async {
    // Bandeja compartida por red: reclama el pedido antes de cargar el
    // resto para que otro local no lo oferte a la vez. Solo aplica al crear.
    if (!_isEditMode && !await _reclamarSolicitud()) return;

    await Future.wait([
      _loadProveedor(),
      _loadSolicitudData(),
      _loadReadiness(),
      _cargarLimiteFotos(),
      _loadTieneSucursales(),
    ]);
    if (_isEditMode) {
      await _loadOfertaExistente();
    }
  }

  /// Determina si mostrar "Notas"/"Trasladar" en la cabecera (ver
  /// [_tieneSucursales]); un fallo no debe bloquear el resto de la pantalla.
  Future<void> _loadTieneSucursales() async {
    try {
      final locales = await _storeMemberService.getMyStores();
      if (!mounted) return;
      final tieneSucursales = locales.any((s) => s.tipoLocal != 'MATRIZ');
      if (tieneSucursales != _tieneSucursales) {
        setState(() => _tieneSucursales = tieneSucursales);
      }
    } catch (_) {
      // Silencioso a propósito: ver comentario de arriba.
    }
  }

  /// `true` si el pedido quedó reclamado para este local (o el reclamo
  /// falló por un error ajeno); `false` solo si otro local ya lo tiene.
  Future<bool> _reclamarSolicitud() async {
    try {
      await _solicitudService.reclamarSolicitud(widget.solicitudId);
      return true;
    } on SolicitudException catch (e) {
      if (e.statusCode == 409) {
        if (!mounted) return false;
        await AppDialog.blocked(
          context,
          title: 'Pedido en curso',
          message: e.message,
        );
        if (mounted) Navigator.pop(context);
        return false;
      }
      // Otro tipo de error (red, 404, etc.) no debe bloquear el flujo: el
      // servidor igual revalida todo al enviar la oferta.
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Revalida el reclamo justo antes de enviar: pudo expirar mientras se
  /// llenaba el formulario; ofrece reclamar de nuevo en vez de perderlo.
  Future<bool> _revalidarReclamoAntesDeEnviar() async {
    try {
      await _solicitudService.reclamarSolicitud(widget.solicitudId);
      return true;
    } on SolicitudException catch (e) {
      if (e.statusCode != 409) return true;
      if (!mounted) return false;
      final reintentar = await AppDialog.confirm(
        context,
        title: 'El pedido cambió de manos',
        message: '${e.message}. ¿Quieres intentar reclamarlo de nuevo?',
        confirmLabel: 'Reclamar de nuevo',
        cancelLabel: 'Cancelar',
      );
      if (!reintentar) return false;
      return _revalidarReclamoAntesDeEnviar();
    } catch (_) {
      return true;
    }
  }

  /// Traslado a otro local: propone el pedido con ventana de 10 minutos
  /// para confirmar, no lo asigna de una; la pantalla se cierra al proponerlo.
  Future<void> _trasladarPedido() async {
    final storeService = StoreMemberService();
    List<Store> locales;
    try {
      locales = await storeService.getMyStores();
    } on StoreMemberException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo cargar tu red',
        message: e.message,
      );
      return;
    } finally {
      storeService.dispose();
    }

    final otros = locales.where((s) => s.id != _selectedLocalId).toList();
    if (otros.isEmpty) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No hay a quién trasladar',
        message: 'Tu red solo tiene este local registrado.',
      );
      return;
    }

    if (!mounted) return;
    final destino = await showModalBottomSheet<Store>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: EdgeInsets.all(
                AppTheme.scale(context, AppTheme.spacing16),
              ),
              child: Text(
                _isEditMode ? 'Trasladar esta oferta a...' : 'Trasladar a...',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 16),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final local in otros)
              ListTile(
                leading: Icon(
                  local.tipoLocal == 'MATRIZ'
                      ? LucideIcons.building2
                      : LucideIcons.store,
                  color: AppTheme.primaryColor,
                ),
                title: Text(local.nombreMostrado),
                subtitle: local.activoRecibirSolicitudes
                    ? null
                    : const Text(
                        'Con la recepción de pedidos apagada',
                        style: TextStyle(color: AppTheme.warningColor),
                      ),
                onTap: () => Navigator.pop(ctx, local),
              ),
          ],
        ),
      ),
    );
    if (destino == null || !mounted) return;

    final traspasoService = TraspasoService();
    try {
      await traspasoService.crearTraspaso(
        widget.solicitudId,
        destino.id,
        ofertaId: _isEditMode ? widget.ofertaId : null,
      );
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'Traslado propuesto',
        message:
            '${destino.nombreMostrado} tiene 10 minutos para confirmarlo. '
            'Si no responde, pasa solo al siguiente local de tu cadena.',
      );
      if (mounted) Navigator.pop(context);
    } on TraspasoException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo trasladar',
        message: e.message,
      );
    } finally {
      traspasoService.dispose();
    }
  }

  Future<void> _loadReadiness() async {
    try {
      final readiness = await _ofertaService.getOfferReadiness();
      if (!mounted) return;
      setState(() {
        _readiness = readiness;
      });
    } catch (e) {
      // No bloquear la pantalla si falla la verificación; el backend
      // valida igualmente al enviar.
      debugPrint('[CrearOfertaScreen] Error verificando requisitos: $e');
    }
  }

  Future<void> _loadOfertaExistente() async {
    try {
      final oferta = await _solicitudService.getRequestOfferDetail(
        widget.solicitudId,
        widget.ofertaId!,
      );
      if (!mounted) return;

      final productos = oferta.detalles
          .where((d) => d.nombreProducto != null && d.precioUnitario != null)
          .map(
            (d) => ProductoOferta(
              nombre: d.nombreProducto!,
              precioUnitario: d.precioUnitario!,
              cantidad: d.cantidad ?? 1,
            ),
          )
          .toList();

      final retiro = oferta.logistica.retiroTienda != null;
      // Pago en el local siempre implica retiro únicamente, sin importar
      // qué traiga guardado la oferta.
      final domicilio =
          oferta.logistica.envioDomicilio != null && !oferta.aceptaPagoLocal;
      final domicilioEtaMin =
          oferta.logistica.envioDomicilio?.tiempoEstimadoMinutos;
      final retiroEtaMinRaw =
          oferta.logistica.retiroTienda?.tiempoEstimadoMinutos ?? 0;
      final retiroEtaMin = retiroEtaMinRaw > 0 ? retiroEtaMinRaw : null;
      final costo = domicilio
          ? oferta.logistica.envioDomicilio!.recargo.toStringAsFixed(2)
          : '';
      final mensaje = oferta.descripcion.trim();

      setState(() {
        _productosOferta
          ..clear()
          ..addAll(productos);
        _mensajeController.text = mensaje;
        _tieneImagenExistente = oferta.imagenId != null;
        _imagenesExistentesIds = oferta.imagenesIds;
        _tieneProformaExistente = oferta.tieneProforma;
        _descripcionEvidenciaController.text =
            oferta.descripcionEvidencia ?? '';
        _ofreceRetiroTienda = retiro;
        _ofreceEnvioDomicilio = domicilio;
        _aceptaPagoLocal = oferta.aceptaPagoLocal;
        _aceptaTransferencia = oferta.aceptaTransferencia;
        _applyEtaSelection(
          minutos: domicilioEtaMin,
          onPreset: (v) => _domicilioEtaPresetMinutos = v,
          onCustom: (v) => _domicilioEtaCustom = v,
          horasController: _domicilioEtaHorasController,
          minutosController: _domicilioEtaMinutosController,
        );
        _applyEtaSelection(
          minutos: retiroEtaMin,
          onPreset: (v) => _retiroEtaPresetMinutos = v,
          onCustom: (v) => _retiroEtaCustom = v,
          horasController: _retiroEtaHorasController,
          minutosController: _retiroEtaMinutosController,
        );
        _costoEnvioController.text = costo;
        // Sin esto, "Precio total" arranca vacío al editar una oferta sin
        // foto y bloquea el guardado aunque el monto ya estaba en el backend.
        _precioTotalController.text = oferta.subtotalProductos.toStringAsFixed(
          2,
        );

        _initialProductos = List<ProductoOferta>.from(productos);
        _initialOfreceRetiroTienda = retiro;
        _initialOfreceEnvioDomicilio = domicilio;
        _initialAceptaPagoLocal = oferta.aceptaPagoLocal;
        _initialAceptaTransferencia = oferta.aceptaTransferencia;
        _initialDomicilioEtaMin = domicilioEtaMin;
        _initialRetiroEtaMin = retiroEtaMin;
        _initialCostoEnvio = costo;
        _initialMensaje = mensaje;
        _initialTieneImagenExistente = _tieneImagenExistente;
        _initialEfectivoSubtotal = oferta.subtotalProductos;
        _initialTieneProforma = _tieneProformaExistente;
        _initialDescripcionEvidencia = _descripcionEvidenciaController.text;
      });
    } catch (e) {
      debugPrint('[CrearOfertaScreen] Error cargando oferta existente: $e');
    }
  }

  bool get _hasChanges {
    if (!_isEditMode) return true;
    if (_initialProductos == null) return false;
    if (_productosOferta.length != _initialProductos!.length) return true;
    for (int i = 0; i < _productosOferta.length; i++) {
      final a = _productosOferta[i];
      final b = _initialProductos![i];
      if (a.nombre != b.nombre ||
          a.precioUnitario != b.precioUnitario ||
          (a.cantidad ?? 1) != (b.cantidad ?? 1)) {
        return true;
      }
    }
    if (_ofreceRetiroTienda != _initialOfreceRetiroTienda) return true;
    if (_ofreceEnvioDomicilio != _initialOfreceEnvioDomicilio) return true;
    if (_aceptaPagoLocal != _initialAceptaPagoLocal) return true;
    if (_aceptaTransferencia != _initialAceptaTransferencia) return true;
    if (_minutosEntregaDomicilio != _initialDomicilioEtaMin) return true;
    if (_minutosRetiroTienda != _initialRetiroEtaMin) return true;
    if (_costoEnvioController.text != _initialCostoEnvio) return true;
    if (_mensajeController.text.trim() != _initialMensaje) return true;
    if (_fotos.isNotEmpty) return true;
    if (_tieneImagenExistente != _initialTieneImagenExistente) return true;
    if (_proformaPdfBytes != null) return true;
    if (_tieneProformaExistente != _initialTieneProforma) return true;
    if (_descripcionEvidenciaController.text != _initialDescripcionEvidencia) {
      return true;
    }
    // El bucle de arriba solo compara productos ("Con desglose"); un cambio
    // de monto en modo "Precio total" no lo detecta y el botón quedaba deshabilitado.
    if (_totalEfectivo != _initialEfectivoSubtotal) return true;
    return false;
  }

  /// Mapea minutos guardados a la selección de chips: preset exacto si
  /// existe, personalizado (horas + minutos) en caso contrario.
  void _applyEtaSelection({
    required int? minutos,
    required void Function(int?) onPreset,
    required void Function(bool) onCustom,
    required TextEditingController horasController,
    required TextEditingController minutosController,
  }) {
    if (minutos == null) {
      onPreset(null);
      onCustom(false);
      horasController.clear();
      minutosController.clear();
      return;
    }
    if (_etaPresetsMinutos.contains(minutos)) {
      onPreset(minutos);
      onCustom(false);
      horasController.clear();
      minutosController.clear();
    } else {
      onPreset(null);
      onCustom(true);
      horasController.text = (minutos ~/ 60).toString();
      minutosController.text = (minutos % 60).toString();
    }
  }

  Future<void> _loadSolicitudData() async {
    try {
      final solicitud = await _solicitudService.getRequestById(
        widget.solicitudId,
      );
      if (!mounted) return;

      setState(() => _solicitudDetail = solicitud);

      if (solicitud.imagenId != null) {
        _fotosSolicitud = solicitud.imagenesIds.isNotEmpty
            ? solicitud.imagenesIds
            : [solicitud.imagenId!];
      }

      if (!mounted) return;
      setState(() {
        _isLoadingSolicitud = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorGeneral =
            'Error al cargar datos de la solicitud: ${e.toString()}';
        _isLoadingSolicitud = false;
      });
    }
  }

  Future<void> _cargarLimiteFotos() async {
    final max = await AppConfigService().ofertaImagenesMax();
    if (max != null && mounted && max != _maxFotos) {
      setState(() => _maxFotos = max);
    }
  }

  Future<void> _loadProveedor() async {
    try {
      final proveedor = await _proveedorService.getAuthenticatedProvider();
      if (!mounted) return;

      setState(() {
        _proveedor = proveedor;
        _selectedLocalId = proveedor.primerLocalId;
        _isLoadingProveedor = false;
      });
      // Informativa, no bloquea el armado de la oferta si falla o tarda --
      // mismo criterio que _readiness.
      unawaited(_cargarDistanciaEstimada());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorGeneral = AppErrorMessages.fromException(e);
        _isLoadingProveedor = false;
      });
    }
  }

  /// Distancia informativa entre el local del proveedor y el cliente, para
  /// ayudar a decidir el costo de envío. No bloquea nada si falla.
  Future<void> _cargarDistanciaEstimada() async {
    final localId = _selectedLocalId;
    if (localId == null) return;
    try {
      final distancia = await _ofertaService.getDistanciaEstimada(
        solicitudId: widget.solicitudId,
        localId: localId,
      );
      if (!mounted) return;
      setState(() => _distanciaEstimada = distancia);
    } catch (e) {
      debugPrint('[CrearOfertaScreen] Error calculando distancia: $e');
    }
  }

  void _agregarProducto(ProductoOferta producto) {
    // _updateState (no setState a secas): el chip de ítems y la lista viven
    // dentro del bottom sheet de "Precio", que tiene su propio setState
    // (_sheetSetState) -- sin refrescarlo también, el producto se agrega
    // igual pero la hoja abierta se queda mostrando el conteo viejo hasta
    // cerrarla y volver a abrirla.
    _updateState(() {
      _productosOferta.add(producto);
      _productosError = false;
      _errorGeneral = null;
    });
  }

  void _eliminarProducto(int index) {
    _updateState(() {
      _productosOferta.removeAt(index);
      _errorGeneral = null;
    });
  }

  void _editarProducto(int index, ProductoOferta producto) {
    _updateState(() {
      _productosOferta[index] = producto;
      _productosError = false;
      _errorGeneral = null;
    });
  }

  double get _subtotal => _productosOferta.fold(0, (sum, p) => sum + p.total);

  double? get _parsedPrecioTotal {
    final v = _precioTotalController.text.trim().replaceAll(',', '.');
    if (v.isEmpty) return null;
    return double.tryParse(v);
  }

  /// "Con desglose" solo tiene sentido con fotos que itemizar. `_modoExpress`
  /// queda intacta; este getter decide el comportamiento real según la evidencia.
  bool get _mostrarToggleDesglose => _tieneFoto;

  bool get _efectivoModoExpress => _modoExpress || !_mostrarToggleDesglose;

  bool get _hasValidPrice {
    if (_efectivoModoExpress) {
      final p = _parsedPrecioTotal;
      return p != null && p > 0;
    }
    return _productosOferta.isNotEmpty;
  }

  double get _totalEfectivo =>
      _efectivoModoExpress ? (_parsedPrecioTotal ?? 0) : _subtotal;

  int? _minutosFromHorasMinutos(
    TextEditingController horasController,
    TextEditingController minutosController,
  ) {
    final horasText = horasController.text.trim();
    final minutosText = minutosController.text.trim();
    if (horasText.isEmpty && minutosText.isEmpty) return null;
    final horas = int.tryParse(horasText) ?? 0;
    final minutos = int.tryParse(minutosText) ?? 0;
    final total = horas * 60 + minutos;
    return total > 0 ? total : null;
  }

  int? get _minutosEntregaDomicilio {
    if (_domicilioEtaCustom) {
      return _minutosFromHorasMinutos(
        _domicilioEtaHorasController,
        _domicilioEtaMinutosController,
      );
    }
    return _domicilioEtaPresetMinutos;
  }

  int? get _minutosRetiroTienda {
    if (_retiroEtaCustom) {
      return _minutosFromHorasMinutos(
        _retiroEtaHorasController,
        _retiroEtaMinutosController,
      );
    }
    return _retiroEtaPresetMinutos;
  }

  bool get _ambosMetodosEntregaActivos =>
      _ofreceRetiroTienda && _ofreceEnvioDomicilio && !_aceptaPagoLocal;

  /// Cuál tarjeta muestra el formulario completo cuando ambos métodos están
  /// activos; sin selección explícita, "Retiro en el local" gana por defecto.
  bool get _retiroExpandido =>
      !_ambosMetodosEntregaActivos ||
      (_metodoEntregaExpandido ?? 'retiro') == 'retiro';
  bool get _domicilioExpandido =>
      !_ambosMetodosEntregaActivos ||
      (_metodoEntregaExpandido ?? 'retiro') == 'domicilio';

  String _etaLabel(int minutos) {
    if (minutos < 60) return '$minutos min';
    final horas = minutos / 60;
    final h = minutos ~/ 60;
    final m = minutos % 60;
    if (m == 0) return h == 1 ? '1 hora' : '$h horas';
    return '${_formatCompactNumber(horas)} horas';
  }

  double? get _parsedCostoEnvio {
    final value = _costoEnvioController.text.trim().replaceAll(',', '.');
    if (value.isEmpty) return null;
    return double.tryParse(value);
  }

  String _formatCompactNumber(double value) {
    var formatted = value.toStringAsFixed(2);
    formatted = formatted.replaceFirst(RegExp(r'\.?0+$'), '');
    return formatted;
  }

  Future<void> _seleccionarFoto(ImageSource source) async {
    try {
      final espacio = _maxFotos - _fotos.length;
      if (espacio <= 0) {
        if (mounted) {
          AppDialog.warn(
            context,
            title: 'Máximo de fotos',
            message: 'Ya agregaste el máximo de $_maxFotos fotos.',
          );
        }
        return;
      }

      if (source == ImageSource.camera) {
        final foto = await ImageCompressionService.pickOne(
          source: source,
          preset: ImagePreset.catalogo,
        );
        if (foto == null || !mounted) return;
        setState(() {
          _fotos.add(foto);
          _evidenciaFoco = _EvidenciaFoco.foto;
        });
        _irAUltimaFoto();
        return;
      }

      final seleccion = await ImageCompressionService.pickMultiple(
        preset: ImagePreset.catalogo,
        maximo: espacio,
      );
      if (!mounted) return;
      setState(() {
        _fotos.addAll(seleccion.images);
        _evidenciaFoco = _EvidenciaFoco.foto;
      });
      _irAUltimaFoto();
      if (seleccion.omitidas > 0) {
        AppDialog.warn(
          context,
          title: 'Máximo de fotos',
          message:
              'Solo puedes agregar $_maxFotos fotos, así que se tomaron las '
              'primeras ${seleccion.images.length}.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error de imagen',
        message:
            'No pudimos procesar la imagen seleccionada. Por favor, intenta con otra o revisa los permisos de la aplicación.\n\nDetalles: $e',
        icon: LucideIcons.circleAlert,
      );
    }
  }

  void _irAUltimaFoto() {
    final total = _fotos.length;
    if (total == 0 || !_fotoPageController.hasClients) return;
    _fotoPageController.jumpToPage(total - 1);
    setState(() => _fotoActualIndex = total - 1);
  }

  void _showPhotoOptions() {
    showModalBottomSheet<void>(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(LucideIcons.camera),
              title: const Text('Tomar foto'),
              onTap: () {
                Navigator.pop(context);
                _seleccionarFoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(LucideIcons.images),
              title: const Text('Seleccionar de galería'),
              onTap: () {
                Navigator.pop(context);
                _seleccionarFoto(ImageSource.gallery);
              },
            ),
            if (_fotos.isNotEmpty)
              ListTile(
                leading: const Icon(
                  LucideIcons.trash2,
                  color: AppTheme.errorColor,
                ),
                title: Text(
                  _fotos.length == 1
                      ? 'Eliminar foto'
                      : 'Eliminar las ${_fotos.length} fotos',
                ),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _fotos.clear();
                    if (!_tieneFoto) _evidenciaFoco = _EvidenciaFoco.ninguna;
                  });
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _seleccionarProformaPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty || !mounted) return;

    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      AppDialog.blocked(
        context,
        title: 'Error de archivo',
        message: 'No se pudo leer el PDF.',
      );
      return;
    }

    final error = DocumentValidationUtils.validatePdf(bytes, file.name);
    if (error != null) {
      AppDialog.blocked(context, title: 'Error de archivo', message: error);
      return;
    }

    setState(() {
      _proformaPdfBytes = bytes;
      _proformaPdfNombre = file.name;
      _tieneProformaExistente = false;
    });
    _enfocarPdf();
  }

  /// Resuelve los bytes del PDF (recién elegido u ya guardado) a un archivo
  /// temporal, único formato que acepta `PDFView`.
  Future<String> _resolverPdfPath() async {
    final bytes =
        _proformaPdfBytes ??
        await _ofertaService.getOfferProformaBytes(widget.ofertaId!);
    final dir = await Directory.systemTemp.createTemp('proforma_');
    final file = File('${dir.path}/proforma.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  void _enfocarPdf() {
    setState(() {
      _evidenciaFoco = _EvidenciaFoco.pdf;
      _pdfPathFuture = _resolverPdfPath();
    });
  }

  void _quitarProforma() {
    setState(() {
      _proformaPdfBytes = null;
      _proformaPdfNombre = null;
      _tieneProformaExistente = false;
      _pdfPathFuture = null;
      if (_evidenciaFoco == _EvidenciaFoco.pdf) {
        _evidenciaFoco = _EvidenciaFoco.ninguna;
      }
    });
  }

  Future<void> _showDescripcionEvidenciaSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing20),
            AppTheme.scale(context, AppTheme.spacing20),
            AppTheme.scale(context, AppTheme.spacing20),
            MediaQuery.of(sheetContext).viewInsets.bottom +
                AppTheme.scale(context, AppTheme.spacing24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Text(
                  'Describe tu oferta',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: AppTheme.scaleText(context, 16),
                  ),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              TextField(
                controller: _descripcionEvidenciaController,
                maxLines: 5,
                maxLength: 500,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText:
                      'Escribe aqui los productos que vas a incluir en tu oferta.',
                  border: OutlineInputBorder(),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              CustomButton(
                text: 'Aceptar',
                onPressed: () => Navigator.pop(sheetContext),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    setState(() {
      _descripcionEvidenciaController.text = _descripcionEvidenciaController
          .text
          .trim();
      _evidenciaFoco = _tieneDescripcionEvidencia
          ? _EvidenciaFoco.descripcion
          : _EvidenciaFoco.ninguna;
    });
  }

  Future<void> _openProductSheet({
    int? index,
    ProductoOferta? initialProducto,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing20),
              AppTheme.scale(context, AppTheme.spacing20),
              AppTheme.scale(context, AppTheme.spacing20),
              MediaQuery.of(sheetContext).viewInsets.bottom +
                  AppTheme.scale(context, AppTheme.spacing24),
            ),
            child: SingleChildScrollView(
              child: AgregarProductoForm(
                initialProducto: initialProducto,
                title: index == null ? 'Agregar Producto' : 'Editar Producto',
                submitLabel: index == null ? 'Agregar' : 'Actualizar',
                showCard: false,
                showSuccessDialog: false,
                onClose: () => Navigator.of(sheetContext).pop(),
                onAgregar: (producto) {
                  Navigator.of(sheetContext).pop();
                  if (index == null) {
                    _agregarProducto(producto);
                  } else {
                    _editarProducto(index, producto);
                  }
                },
              ),
            ),
          ),
        );
      },
    );
  }

  bool get _faltaCuentaBancaria =>
      _aceptaTransferencia &&
      _readiness != null &&
      !_readiness!.tieneCuentaBancaria;

  // El backend rechaza ofertar sin Nivel 1 aprobado -- se verifica antes de
  // enviar para no depender del 403 genérico.
  bool get _faltaNivel1 =>
      _proveedor != null && _proveedor!.estado != EstadoProveedorEnum.activo;

  Future<void> _handleSendTap() async {
    if (_faltaNivel1) {
      // Re-verificar en caso de que haya ido a completar la verificación
      // y vuelto.
      await _loadProveedor();

      if (_faltaNivel1) {
        if (!mounted) return;
        await _abrirVerificacionNegocio();
        return;
      }
    }

    if (_faltaCuentaBancaria) {
      // Re-verificar en caso de que haya ido al perfil a registrar la
      // cuenta y vuelto.
      await _loadReadiness();

      if (_faltaCuentaBancaria) {
        if (!mounted) return;
        await _abrirRegistroDeCuenta();
        return;
      }
    }

    await _enviarOferta();
  }

  Future<void> _abrirVerificacionNegocio() async {
    final proveedor = _proveedor;
    if (proveedor == null) return;
    final enRevision = proveedor.estado == EstadoProveedorEnum.pendiente;
    final accepted = await AppDialog.warn(
      context,
      title: 'Verificación necesaria',
      message: enRevision
          ? 'La verificación de identidad de tu negocio está en revisión. '
                'Podrás ofertar apenas sea aprobada.'
          : 'Debes completar la verificación de identidad de tu negocio '
                'antes de poder emitir ofertas.',
      confirmLabel: enRevision ? 'Ver estado' : 'Completar verificación',
    );
    if (accepted && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VerificarIdentidadNegocioScreen(proveedor: proveedor),
        ),
      );
      if (mounted) await _loadProveedor();
    }
  }

  Future<void> _abrirRegistroDeCuenta() async {
    final accepted = await AppDialog.warn(
      context,
      title: 'Configuración necesaria',
      message:
          'Debes tener al menos una cuenta bancaria registrada para poder '
          'emitir ofertas. Esto permite que el cliente sepa dónde realizar '
          'el pago.',
      confirmLabel: 'Registrar cuenta',
    );
    if (accepted && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CuentasUsuarioScreen()),
      );
      if (mounted) await _loadReadiness();
    }
  }

  StateSetter? _sheetSetState;

  void _updateState(VoidCallback fn) {
    setState(fn);
    _sheetSetState?.call(() {});
  }

  Future<void> _showBottomSheetContent({
    required String title,
    required WidgetBuilder builder,
    bool Function()? canAccept,
    bool centerTitle = false,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          _sheetSetState = setSheetState;
          return AppBottomSheet(
            maxHeightFraction: 0.85,
            title: title,
            centerTitle: centerTitle,
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                  builder(context),
                  _buildSheetAcceptButton(
                    enabled: canAccept?.call() ?? true,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => _sheetSetState = null);
  }

  /// Botón "Aceptar" al final de cada hoja de paso, para confirmar que la
  /// información llenada en ese paso es correcta antes de cerrarla.
  Widget _buildSheetAcceptButton({
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing20),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing20),
        0,
      ),
      child: CustomButton(
        text: 'Aceptar',
        onPressed: onTap,
        isDisabled: !enabled,
      ),
    );
  }

  void _showPrecioSheet() {
    // Con PDF y sin foto, el precio ya está escrito en el documento -- acá
    // solo se confirma, no se vuelve a construir desde cero.
    final soloProforma = _tieneProforma && !_tieneFoto;
    _showBottomSheetContent(
      title: soloProforma
          ? '¿Cuál es el precio total que indica tu PDF?'
          : '¿Cuál es el precio total de tu oferta?',
      canAccept: () => _hasValidPrice,
      builder: (_) => Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_mostrarToggleDesglose) ...[
              _buildModoToggle(),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            ],
            if (_efectivoModoExpress)
              _buildExpressPriceSection()
            else
              _buildProductsSection(),
          ],
        ),
      ),
    );
  }

  void _showDetallesSheet() {
    _showBottomSheetContent(
      title: 'Detalles de tu oferta',
      centerTitle: true,
      canAccept: () => _hasPago && _hasEntrega,
      builder: (_) => Form(
        key: _logisticsFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMetodoPagoSection(),
            Divider(
              height: AppTheme.scale(context, AppTheme.spacing24),
              color: AppTheme.border,
            ),
            _buildLogisticaSection(),
            Divider(
              height: AppTheme.scale(context, AppTheme.spacing24),
              color: AppTheme.border,
            ),
            _buildMessageSection(),
          ],
        ),
      ),
    );
  }

  /// `null` = sin cambios (edición) o sin proforma (creación), `''` =
  /// se quitó la que ya tenía, un valor no vacío = nueva/reemplazo.
  String? get _proformaPdfBase64ParaEnviar {
    if (_proformaPdfBytes != null) return base64Encode(_proformaPdfBytes!);
    if (_isEditMode && _initialTieneProforma && !_tieneProformaExistente) {
      return '';
    }
    return null;
  }

  List<String>? get _imagenesBase64ParaEnviar {
    if (_fotos.isNotEmpty) {
      return _fotos.map((f) => f.base64).toList();
    }
    if (_isEditMode && _initialTieneImagenExistente && !_tieneImagenExistente) {
      return const [];
    }
    return null;
  }

  Future<void> _enviarOferta() async {
    if (_isSending) return;

    if (!_hasValidPrice) {
      setState(() {
        if (_efectivoModoExpress) {
          _errorGeneral = 'Ingresa el precio total de tu oferta';
        } else {
          _productosError = true;
        }
      });
      return;
    }

    if (!_tieneEvidencia) {
      setState(() {
        _errorGeneral =
            'Agrega una foto, una proforma en PDF o describe lo que ofreces';
      });
      return;
    }

    if (_proveedor == null || _selectedLocalId == null) {
      setState(() {
        _errorGeneral = 'No se pudo obtener la informacion del negocio';
      });
      return;
    }

    if (!_aceptaPagoLocal && !_aceptaTransferencia) {
      setState(() {
        _errorGeneral = 'Debes aceptar al menos un método de pago';
      });
      return;
    }

    if (!_ofreceRetiroTienda && !_ofreceEnvioDomicilio) {
      setState(() {
        _errorGeneral = 'Debes ofrecer al menos una modalidad de entrega';
      });
      return;
    }

    final domicilioEta = _ofreceEnvioDomicilio
        ? _minutosEntregaDomicilio
        : null;
    final costoEnvio = _ofreceEnvioDomicilio ? _parsedCostoEnvio : null;

    if (_ofreceEnvioDomicilio && (domicilioEta == null || domicilioEta <= 0)) {
      setState(() {
        _errorGeneral =
            'Debes ingresar un tiempo estimado válido para envío a domicilio';
      });
      return;
    }
    if (_ofreceEnvioDomicilio && (costoEnvio == null || costoEnvio < 0)) {
      setState(() {
        _errorGeneral = 'Debes ingresar un costo de envío válido';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _errorGeneral = null;
    });

    if (!_isEditMode && !await _revalidarReclamoAntesDeEnviar()) {
      if (mounted) setState(() => _isSending = false);
      return;
    }

    try {
      final efectivoSubtotal = _efectivoModoExpress
          ? _parsedPrecioTotal!
          : _subtotal;
      final detalles = _efectivoModoExpress
          ? [
              DetalleOferta(
                nombreProducto: _solicitudDetail?.titulo ?? 'Oferta',
                precioUnitario: _parsedPrecioTotal!,
                cantidad: 1,
                subtotalLinea: _parsedPrecioTotal!,
              ),
            ]
          : _productosOferta.map((p) {
              return DetalleOferta(
                nombreProducto: p.nombre,
                precioUnitario: p.precioUnitario,
                cantidad: p.cantidad ?? 1,
                subtotalLinea: p.total,
              );
            }).toList();

      // La descripción es solo el mensaje al cliente; los productos
      // viajan únicamente en los detalles.
      final descripcion = _mensajeController.text.trim();

      final logistica = OfertaLogistica(
        retiroTienda: _ofreceRetiroTienda
            ? OfertaEntrega(
                tipoEntrega: TipoEntregaOfertaEnum.retiroTienda,
                tiempoEstimadoMinutos: _minutosRetiroTienda ?? 0,
                recargo: 0,
                total: efectivoSubtotal,
              )
            : null,
        envioDomicilio: _ofreceEnvioDomicilio
            ? OfertaEntrega(
                tipoEntrega: TipoEntregaOfertaEnum.envioDomicilio,
                tiempoEstimadoMinutos: domicilioEta,
                recargo: costoEnvio ?? 0,
                total: efectivoSubtotal + (costoEnvio ?? 0),
              )
            : null,
      );

      final descripcionEvidencia = _descripcionEvidenciaController.text.trim();

      final OfertaResponse ofertaResultado;

      if (_isEditMode) {
        final updateRequest = OfertaUpdateRequest(
          descripcion: descripcion,
          subtotalProductos: efectivoSubtotal,
          logistica: logistica,
          aceptaPagoLocal: _aceptaPagoLocal,
          aceptaTransferencia: _aceptaTransferencia,
          imagenesBase64: _imagenesBase64ParaEnviar,
          descripcionEvidencia: descripcionEvidencia,
          proformaPdfBase64: _proformaPdfBase64ParaEnviar,
          proformaNombreArchivo: _proformaPdfNombre,
          estado: EstadoOfertaEnum.activo,
          detalles: detalles,
        );
        ofertaResultado = await _ofertaService.updateOffer(
          widget.ofertaId!,
          updateRequest,
        );
      } else {
        final request = OfertaCreateRequest(
          solicitudId: widget.solicitudId,
          proveedorId: _proveedor!.id,
          localId: _selectedLocalId!,
          descripcion: descripcion,
          subtotalProductos: efectivoSubtotal,
          logistica: logistica,
          aceptaPagoLocal: _aceptaPagoLocal,
          aceptaTransferencia: _aceptaTransferencia,
          imagenesBase64: _fotos.map((f) => f.base64).toList(),
          descripcionEvidencia: descripcionEvidencia.isEmpty
              ? null
              : descripcionEvidencia,
          proformaPdfBase64: _proformaPdfBase64ParaEnviar,
          proformaNombreArchivo: _proformaPdfNombre,
          estado: EstadoOfertaEnum.activo,
          detalles: detalles,
        );
        ofertaResultado = await _ofertaService.createOffer(request);
        // Esta solicitud sale de "disponibles" al tener ya una oferta mía —
        // refresca el badge de "Pedidos por responder" al instante.
        if (mounted) context.read<PedidosRefreshSignal>().notify();
      }

      if (!mounted) return;
      _showSuccessDialog(ofertaResultado);
    } on OfertaException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorGeneral = e.message;
        _isSending = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorGeneral = AppErrorMessages.unexpectedError;
        _isSending = false;
      });
    }
  }

  // No async: usar `sheetCtx` y luego `context` en secuencia causaba un pop
  // extra que descartaba request_detail_screen.
  void _showSuccessDialog(OfertaResponse oferta) {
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
              IconBadge(
                icon: LucideIcons.checkCircle,
                color: AppTheme.successColor,
                size: AppTheme.dialogLargeIconCircleSize,
                iconSize: AppTheme.icon40,
                alpha: 0.12,
                borderRadius: AppTheme.dialogLargeIconCircleSize / 2,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),

              Text(
                _isEditMode ? 'Oferta actualizada' : 'Oferta enviada',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 20),
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                _isEditMode
                    ? 'El cliente verá los cambios en su lista de ofertas.'
                    : 'El cliente ya puede ver tu oferta y aceptarla.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.overlayStrong,
                  height: 1.4,
                ),
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),

              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: _buildConfirmationSummary(oferta),
              ),

              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),

              // CTA: pop sheet (top) → pop screen (siguiente)
              CustomButton(
                text: _isEditMode ? 'Ver oferta actualizada' : 'Ver mi oferta',
                onPressed: () {
                  Navigator.of(context).pop(); // cierra la sheet
                  Navigator.of(context).pop(true); // cierra CrearOfertaScreen
                },
                height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmationSummary(OfertaResponse oferta) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        border: Border.all(color: AppTheme.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < _productosOferta.length; i++) ...[
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing16),
                  vertical: AppTheme.scale(context, AppTheme.spacing10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_productosOferta[i].cantidad ?? 1}× ${_productosOferta[i].nombre}',
                        style: TextStyle(
                          fontSize: AppTheme.scaleText(context, 13),
                          color: AppTheme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '\$${_productosOferta[i].total.toStringAsFixed(2)}',
                      style: AppTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              if (i < _productosOferta.length - 1)
                Divider(height: 1, color: AppTheme.surfaceSubtle),
            ],

            Divider(height: 1, color: AppTheme.border),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing16),
                vertical: AppTheme.scale(context, AppTheme.spacing12),
              ),
              child: Row(
                children: [
                  const Text('Total', style: AppTheme.label),
                  const Spacer(),
                  Text(
                    '\$${oferta.subtotalProductos.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 18),
                      fontWeight: FontWeight.w800,
                      color: AppTheme.successColor,
                    ),
                  ),
                ],
              ),
            ),

            if (oferta.logistica.retiroTienda != null ||
                oferta.logistica.envioDomicilio != null) ...[
              Divider(height: 1, color: AppTheme.border),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing10),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing12),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (oferta.logistica.retiroTienda != null)
                      _deliveryBadge(
                        icon: LucideIcons.store,
                        label: 'Retiro en el local',
                      ),
                    if (oferta.logistica.envioDomicilio != null)
                      _deliveryBadge(
                        icon: LucideIcons.truck,
                        label: oferta.logistica.envioDomicilio!.recargo > 0
                            ? 'Envío +\$${oferta.logistica.envioDomicilio!.recargo.toStringAsFixed(2)}'
                            : 'Envío gratis',
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _deliveryBadge({required IconData icon, required String label}) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing10),
        vertical: AppTheme.scale(context, AppTheme.spacing6),
      ),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppTheme.primaryColor),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing5)),
          Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              fontWeight: FontWeight.w600,
              color: AppTheme.primaryColor,
            ),
          ),
        ],
      ),
    );
  }

  /// Campos obligatorios completos, sin importar si un envío está en
  /// curso.
  bool get _ofertaCompleta =>
      _tieneEvidencia &&
      _hasValidPrice &&
      _hasPago &&
      _hasEntrega &&
      (!_isEditMode || _hasChanges);

  bool get _canSend => _ofertaCompleta && !_isSending;

  @override
  Widget build(BuildContext context) {
    final isLoading = _isLoadingProveedor || _isLoadingSolicitud;

    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: PreferredSize(
        // Header armado a mano: AppBar(toolbarHeight: ..., bottom: ...)
        // no daba control fino sobre el espacio entre el título y la fila
        // de "Pedido" -- ese hueco viene de la lógica interna de AppBar
        // para separar toolbar de bottom, no de ningún padding editable.
        preferredSize: Size.fromHeight(
          AppTheme.scale(context, _tiempoRestanteLabel != null ? 108 : 72),
        ),
        child: SafeArea(
          bottom: false,
          child: Container(
            color: AppTheme.white,
            padding: EdgeInsets.only(
              bottom: AppTheme.scale(context, AppTheme.spacing6),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: AppTheme.scale(context, 36),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: const Icon(LucideIcons.chevronLeft),
                          color: AppTheme.textPrimary,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                      Text(
                        _isEditMode ? 'Editar oferta' : 'Crear Una Oferta',
                        style: AppTheme.titleMedium.copyWith(
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_tienePedidoParaVer)
                      IgIconButton(
                        icon: LucideIcons.eye,
                        label: 'Pedido',
                        color: AppTheme.textPrimary,
                        size: AppTheme.scale(context, 22),
                        onTap: _showSolicitudDetalleSheet,
                      ),
                    // "Notas" y "Trasladar" no aplican a un negocio de un
                    // solo local -- solo se muestran con _tieneSucursales.
                    if (_tieneSucursales) ...[
                      IgIconButton(
                        icon: LucideIcons.stickyNote,
                        label: 'Notas',
                        color: AppTheme.textPrimary,
                        size: AppTheme.scale(context, 22),
                        onTap: () =>
                            showNotasInternasSheet(context, widget.solicitudId),
                      ),
                      if (!isLoading)
                        IgIconButton(
                          icon: LucideIcons.arrowRightLeft,
                          label: 'Trasladar',
                          color: AppTheme.textPrimary,
                          size: AppTheme.scale(context, 22),
                          onTap: _trasladarPedido,
                        ),
                    ],
                  ],
                ),
                if (_tiempoRestanteLabel != null) ...[
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                  LiveTicker(builder: (_) => _buildCountdownRow()),
                ],
              ],
            ),
          ),
        ),
      ),
      body: isLoading ? _buildLoading() : _buildContent(),
    );
  }

  /// Tiempo restante hasta la expiración del pedido (null si no aplica).
  String? get _tiempoRestanteLabel {
    final expiracion = _solicitudDetail?.fechaExpiracion;
    if (expiracion == null) return null;
    final restante = expiracion.difference(DateTime.now());
    if (restante.isNegative) return 'Expirado';
    if (restante.inDays >= 1) {
      return '${restante.inDays}d ${restante.inHours % 24}h';
    }
    if (restante.inHours >= 1) {
      return '${restante.inHours}h ${restante.inMinutes % 60}m';
    }
    return '${restante.inMinutes}m';
  }

  bool get _solicitudExpirada {
    final expiracion = _solicitudDetail?.fechaExpiracion;
    return expiracion != null && expiracion.isBefore(DateTime.now());
  }

  Widget _buildCountdownRow() {
    final label = _tiempoRestanteLabel!;
    final urgente =
        _solicitudExpirada ||
        (_solicitudDetail!.fechaExpiracion!
                .difference(DateTime.now())
                .inMinutes <
            60);
    final color = urgente ? AppTheme.errorColor : AppTheme.overlayStrong;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing10),
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.timer, size: AppTheme.icon14, color: color),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            'Tiempo de expiración del pedido :',
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: AppTheme.primaryColor),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
          Text('Cargando datos...'),
        ],
      ),
    );
  }

  Widget _buildContent() {
    return Column(
      children: [
        if (_errorGeneral != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing8),
              AppTheme.scale(context, AppTheme.spacing16),
              0,
            ),
            child: _buildErrorBanner(),
          ),
        if (_readiness != null && !_readiness!.localConCoordenadas)
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing8),
              AppTheme.scale(context, AppTheme.spacing16),
              0,
            ),
            child: _buildReadinessBanner(),
          ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _evidenciaFoco == _EvidenciaFoco.ninguna
                  ? _buildEvidenciaSection()
                  : _buildEvidenciaFoco(),
              // Píldora de requisitos, solo con evidencia. Oscura sobre la
              // foto a pantalla completa; clara sobre grilla/PDF/descripción.
              if (_tieneEvidencia)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _buildActionBar(
                    oscuro: _evidenciaFoco == _EvidenciaFoco.foto,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Evidencia: tres tarjetas de igual peso (foto/PDF/descripción) ──────
  // Las tres son acumulables e independientes -- ninguna es "la principal".

  bool get _tienePedidoParaVer =>
      _fotosSolicitud.isNotEmpty ||
      (_solicitudDetail?.descripcion.trim().isNotEmpty ?? false);

  Widget _buildEvidenciaSection() {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, 140),
      ),
      children: [
        Text(
          'Foto, proforma en PDF o descripción — al menos una es obligatoria',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 12),
            color: AppTheme.textSecondary,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
        for (final card in _evidenciaCardsOrdenadas())
          Padding(
            padding: EdgeInsets.only(
              bottom: AppTheme.scale(context, AppTheme.spacing12),
            ),
            child: card,
          ),
      ],
    );
  }

  /// La(s) tarjeta(s) ya cargadas saltan arriba de las vacías -- lo que el
  /// proveedor acaba de elegir queda de primero.
  List<Widget> _evidenciaCardsOrdenadas() {
    final llenas = <Widget>[];
    final vacias = <Widget>[];
    (_tieneProforma ? llenas : vacias).add(_buildProformaCard());
    (_tieneFoto ? llenas : vacias).add(_buildFotoCard());
    (_tieneDescripcionEvidencia ? llenas : vacias).add(_buildDescripcionCard());
    return [...llenas, ...vacias];
  }

  Widget _buildEvidenciaCardVacia({
    required IconData icon,
    required String titulo,
    required String subtitulo,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.borderRadius),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
        decoration: BoxDecoration(
          color: AppTheme.white,
          border: Border.all(color: AppTheme.border),
          borderRadius: BorderRadius.circular(AppTheme.borderRadius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: AppTheme.icon28, color: AppTheme.primaryColor),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: AppTheme.scaleText(context, 14),
                color: AppTheme.textPrimary,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
            Text(
              subtitulo,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEvidenciaCardLlena({
    required Widget leading,
    required String titulo,
    required String subtitulo,
    required VoidCallback onTap,
    VoidCallback? onRemove,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.borderRadius),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
        decoration: BoxDecoration(
          color: AppTheme.white,
          border: Border.all(
            color: AppTheme.successColor.withValues(alpha: 0.4),
          ),
          borderRadius: BorderRadius.circular(AppTheme.borderRadius),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                leading,
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.checkCircle2,
                      size: AppTheme.icon16,
                      color: AppTheme.successColor,
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                    Text(
                      titulo,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: AppTheme.scaleText(context, 14),
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  subtitulo,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            if (onRemove != null)
              Positioned(
                top: -AppTheme.scale(context, AppTheme.spacing6),
                right: -AppTheme.scale(context, AppTheme.spacing6),
                child: IconButton(
                  icon: const Icon(LucideIcons.x),
                  iconSize: AppTheme.icon18,
                  color: AppTheme.textTertiary,
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemove,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeadingThumb({required Widget child}) {
    return Container(
      width: AppTheme.scale(context, 48),
      height: AppTheme.scale(context, 48),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.radius6),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _buildFotoCard() {
    if (!_tieneFoto) {
      return _buildEvidenciaCardVacia(
        icon: LucideIcons.camera,
        titulo: 'Foto',
        subtitulo: 'Tomar foto o elegir de galería',
        onTap: _showPhotoOptions,
      );
    }
    final primeraFoto = _fotos.isNotEmpty ? _fotos.first.bytes : null;
    return _buildEvidenciaCardLlena(
      leading: _buildLeadingThumb(
        child: primeraFoto != null
            ? Image.memory(primeraFoto, fit: BoxFit.cover)
            : Icon(LucideIcons.image, color: AppTheme.textSecondary),
      ),
      titulo: 'Foto',
      subtitulo: _fotos.length > 1
          ? '${_fotos.length} fotos agregadas'
          : 'Toca para ver',
      onTap: () => setState(() => _evidenciaFoco = _EvidenciaFoco.foto),
    );
  }

  Widget _buildProformaCard() {
    if (!_tieneProforma) {
      return _buildEvidenciaCardVacia(
        icon: LucideIcons.fileText,
        titulo: 'Proforma en PDF',
        subtitulo: 'Adjuntar archivo',
        onTap: _seleccionarProformaPdf,
      );
    }
    return _buildEvidenciaCardLlena(
      leading: _buildLeadingThumb(
        child: Icon(LucideIcons.fileText, color: AppTheme.primaryColor),
      ),
      titulo: 'Proforma en PDF',
      subtitulo: _proformaPdfNombre ?? 'Toca para ver',
      onTap: _enfocarPdf,
      onRemove: _quitarProforma,
    );
  }

  Widget _buildDescripcionCard() {
    if (!_tieneDescripcionEvidencia) {
      return _buildEvidenciaCardVacia(
        icon: LucideIcons.notepadText,
        titulo: 'Descripción',
        subtitulo: 'Escribe  los productos que ofertas',
        onTap: _showDescripcionEvidenciaSheet,
      );
    }
    return _buildEvidenciaCardLlena(
      leading: _buildLeadingThumb(
        child: Icon(LucideIcons.notepadText, color: AppTheme.primaryColor),
      ),
      titulo: 'Descripción',
      subtitulo: 'Toca para ver',
      onTap: () => setState(() => _evidenciaFoco = _EvidenciaFoco.descripcion),
      onRemove: () => setState(() => _descripcionEvidenciaController.clear()),
    );
  }

  // ── Vista a pantalla completa de la evidencia enfocada ─────────────────
  // Reemplaza la grilla por el contenido completo, con la barra del AppBar
  // siempre visible arriba. No hay forma de "volver a la lista" a propósito
  // -- una vez elegido un tipo de evidencia (foto/PDF/descripción), cambiar
  // de tipo exige quitar la evidencia actual primero (ver _quitarFotoFoco,
  // _quitarProforma, y el reset automático al vaciar la descripción en
  // _showDescripcionEvidenciaSheet), para que el proveedor no combine los
  // tres tipos en la misma oferta.

  Widget _buildEvidenciaFoco() {
    switch (_evidenciaFoco) {
      case _EvidenciaFoco.foto:
        return _buildFotoFoco();
      case _EvidenciaFoco.pdf:
        return _buildPdfFoco();
      case _EvidenciaFoco.descripcion:
        return _buildDescripcionFoco();
      case _EvidenciaFoco.ninguna:
        return const SizedBox.shrink();
    }
  }

  Widget _buildFotoFoco() {
    if (_fotos.isEmpty) {
      // Solo fotos ya guardadas (modo edición): de solo lectura, se piden al
      // backend una por una. Agregar una nueva pasa al carrusel local mutable.
      return Stack(
        fit: StackFit.expand,
        children: [
          ImageCarousel(
            imagenIds: _imagenesExistentesIds,
            fetch: _ofertaService.getOfferImageBytes,
            bottomInset: 140,
            fit: BoxFit.cover,
          ),
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing10),
            left: 0,
            right: 0,
            child: Center(
              child: IgIconsPill(
                color: AppTheme.surfaceSubtle,
                children: [
                  IgIconButton(
                    icon: LucideIcons.plus,
                    label: 'Agregar',
                    color: AppTheme.black,
                    size: AppTheme.scale(context, AppTheme.icon20),
                    onTap: _showPhotoOptions,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final imagenes = _fotos
        .map((f) => MemoryImage(f.bytes) as ImageProvider)
        .toList();
    final indice = _fotoActualIndex.clamp(0, imagenes.length - 1);
    final esPortada = indice == 0;

    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: 'Fotos de tu oferta',
          child: PageView.builder(
            controller: _fotoPageController,
            itemCount: imagenes.length,
            onPageChanged: (i) => setState(() => _fotoActualIndex = i),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => AppImageViewer.show(context, imagenes[i]),
              child: BlurredCoverImage(image: imagenes[i], fit: BoxFit.cover),
            ),
          ),
        ),
        CarouselIndicator(
          itemCount: imagenes.length,
          current: indice,
          bottomInset: 140,
        ),
        Positioned(
          top: AppTheme.scale(context, AppTheme.spacing10),
          left: 0,
          right: 0,
          child: Center(
            child: IgIconsPill(
              color: AppTheme.surfaceSubtle,
              children: [
                if (_fotos.length < _maxFotos)
                  IgIconButton(
                    icon: LucideIcons.plus,
                    label: 'Agregar',
                    color: AppTheme.black,
                    size: AppTheme.scale(context, AppTheme.icon20),
                    onTap: _showPhotoOptions,
                  ),
                if (imagenes.length > 1 && !esPortada)
                  IgIconButton(
                    icon: LucideIcons.star,
                    label: 'Portada',
                    color: AppTheme.black,
                    size: AppTheme.scale(context, AppTheme.icon20),
                    onTap: () => _hacerPortadaFoto(indice),
                  ),
                IgIconButton(
                  icon: LucideIcons.x,
                  label: 'Quitar',
                  color: AppTheme.black,
                  size: AppTheme.scale(context, AppTheme.icon20),
                  onTap: () => _quitarFotoFoco(indice),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// La portada es la que se ve en la tarjeta de evidencia, así que el
  /// proveedor tiene que poder elegirla sin rehacer la selección entera.
  void _hacerPortadaFoto(int indice) {
    setState(() {
      final foto = _fotos.removeAt(indice);
      _fotos.insert(0, foto);
      _fotoActualIndex = 0;
    });
    if (_fotoPageController.hasClients) _fotoPageController.jumpToPage(0);
  }

  void _quitarFotoFoco(int indice) {
    setState(() {
      _fotos.removeAt(indice);
      if (!_tieneFoto) {
        _evidenciaFoco = _EvidenciaFoco.ninguna;
        return;
      }
      final destino = indice >= _fotos.length ? _fotos.length - 1 : indice;
      _fotoActualIndex = destino < 0 ? 0 : destino;
    });
    if (_fotoPageController.hasClients && _fotos.isNotEmpty) {
      _fotoPageController.jumpToPage(_fotoActualIndex);
    }
  }

  Widget _buildPdfFoco() {
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder<String>(
          future: _pdfPathFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: CircularProgressIndicator(color: AppTheme.primaryColor),
              );
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing24),
                  ),
                  child: const Text(
                    'No se pudo cargar la proforma. Intenta de nuevo.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.errorColor),
                  ),
                ),
              );
            }
            return PDFView(
              filePath: snapshot.data!,
              enableSwipe: true,
              swipeHorizontal: false,
              autoSpacing: true,
              pageFling: true,
            );
          },
        ),
        // Sin esto no había forma de sacar la proforma del todo -- "Cambiar"
        // solo la reemplaza por otra, nunca la quita.
        Positioned(
          top: AppTheme.scale(context, AppTheme.spacing10),
          left: AppTheme.scale(context, AppTheme.spacing10),
          child: IgIconsPill(
            color: AppTheme.surfaceSubtle,
            children: [
              IgIconButton(
                icon: LucideIcons.x,
                label: 'Quitar',
                color: AppTheme.black,
                size: AppTheme.scale(context, AppTheme.icon20),
                onTap: _quitarProforma,
              ),
            ],
          ),
        ),
        Positioned(
          top: AppTheme.scale(context, AppTheme.spacing10),
          right: AppTheme.scale(context, AppTheme.spacing10),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusFull),
            onTap: _seleccionarProformaPdf,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing10),
                vertical: AppTheme.scale(context, AppTheme.spacing6),
              ),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.refreshCw,
                    size: AppTheme.icon13,
                    color: AppTheme.primaryColor,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing5)),
                  Text(
                    'Cambiar',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDescripcionFoco() {
    return Container(
      color: AppTheme.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing8),
                AppTheme.scale(context, AppTheme.spacing8),
                AppTheme.scale(context, AppTheme.spacing8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Descripción',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppTheme.scaleText(context, 16),
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _showDescripcionEvidenciaSheet,
                    child: const Text('Editar'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing20),
                  AppTheme.scale(context, AppTheme.spacing8),
                  AppTheme.scale(context, AppTheme.spacing20),
                  AppTheme.scale(context, 140),
                ),
                child: Text(
                  _descripcionEvidenciaController.text.trim(),
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 16),
                    color: AppTheme.textPrimary,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _hasPago => _aceptaPagoLocal || _aceptaTransferencia;
  bool get _hasEntrega => _ofreceRetiroTienda || _ofreceEnvioDomicilio;

  /// Barra inferior propia: requisitos y botón de enviar en una sola
  /// píldora, para no leerse como una segunda barra de navegación.
  Widget _buildActionBar({bool oscuro = false}) {
    // Flota casi siempre sobre fondo claro, pero también sobre la foto a
    // pantalla completa -- ahí necesita el scrim oscuro + texto blanco.
    final fondo = oscuro ? AppTheme.overlayStrong : AppTheme.surfaceSubtle;
    final colorTexto = oscuro ? AppTheme.white : AppTheme.textPrimary;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [fondo, Colors.transparent],
          stops: const [0.0, 1.0],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing12),
            AppTheme.scale(context, AppTheme.spacing24),
            AppTheme.scale(context, AppTheme.spacing12),
            AppTheme.scale(context, AppTheme.spacing30),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_hasValidPrice)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: AppTheme.scale(context, AppTheme.spacing6),
                  ),
                  child: Text(
                    'Total al cliente: \$${_totalEfectivo.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 13),
                      fontWeight: FontWeight.w700,
                      color: colorTexto,
                    ),
                  ),
                ),
              Center(child: _buildRequisitosPill()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRequisitosPill() {
    return IgIconsPill(
      // Agrupación propia: un solo divisor antes de "Enviar"/"Actualizar"
      // (no uno entre cada requisito), así que maneja su propio espaciado.
      showSeparators: false,
      children: [
        _buildRequisitoIcon(
          icon: LucideIcons.dollarSign,
          label: 'Precio',
          completado: _hasValidPrice,
          onTap: _showPrecioSheet,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        // Pago, Entrega y Mensaje viven en un solo sheet ("Detalles"); el
        // check de "completado" solo mira Pago+Entrega, Mensaje no bloquea.
        _buildRequisitoIcon(
          icon: LucideIcons.clipboardList,
          label: 'Detalles',
          completado: _hasPago && _hasEntrega,
          onTap: _showDetallesSheet,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        Container(
          width: 1,
          height: AppTheme.scale(context, AppTheme.icon20),
          color: AppTheme.primaryColor.withValues(alpha: 0.35),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        _buildEnviarIcon(),
      ],
    );
  }

  Widget _buildEnviarIcon() {
    if (_isSending) {
      return Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing6)),
        child: SizedBox(
          width: AppTheme.scale(context, AppTheme.icon20),
          height: AppTheme.scale(context, AppTheme.icon20),
          child: const CircularProgressIndicator(
            strokeWidth: 2,
            color: AppTheme.primaryColor,
          ),
        ),
      );
    }
    return IgIconButton(
      icon: LucideIcons.checkCheck,
      label: _isEditMode ? 'Reenviar' : 'Enviar',
      color: AppTheme.primaryColor,
      size: AppTheme.scale(context, AppTheme.icon20),
      onTap: _canSend ? _handleSendTap : null,
    );
  }

  /// Ícono de requisito con un check superpuesto en cuanto se completa el
  /// campo correspondiente (precio/pago/entrega/mensaje).
  Widget _buildRequisitoIcon({
    required IconData icon,
    required String label,
    required bool completado,
    required VoidCallback onTap,
  }) {
    // Siempre oscuro: IgIconsPill es una cápsula blanca fija, sin importar
    // qué fondo (claro u oscuro) flote detrás de ella.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IgIconButton(
          icon: icon,
          label: label,
          color: AppTheme.black,
          size: AppTheme.scale(context, AppTheme.icon20),
          onTap: onTap,
        ),
        if (completado)
          Positioned(
            top: 0,
            right: 0,
            child: Container(
              decoration: const BoxDecoration(
                color: AppTheme.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.checkCircle,
                size: AppTheme.scale(context, AppTheme.icon12),
                color: AppTheme.successColor,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.errorColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.circleAlert, color: AppTheme.errorColor),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Expanded(
            child: Text(
              _errorGeneral!,
              textAlign: TextAlign.justify,
              style: const TextStyle(color: AppTheme.errorColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModoToggle() {
    return Container(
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
          Container(
            padding: EdgeInsets.all(AppTheme.scale(context, 3)),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppTheme.radius10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildModoTab(
                    label: 'Precio total',
                    selected: _modoExpress,
                    onTap: () => _updateState(() {
                      _modoExpress = true;
                      // Sin esto, cambiar de pestaña con productos ya
                      // cargados hacía "desaparecer" el total del campo.
                      if (_precioTotalController.text.trim().isEmpty &&
                          _subtotal > 0) {
                        _precioTotalController.text = _subtotal.toStringAsFixed(
                          2,
                        );
                      }
                    }),
                  ),
                ),
                Expanded(
                  child: _buildModoTab(
                    label: 'Con desglose',
                    selected: !_modoExpress,
                    onTap: () => _updateState(() => _modoExpress = false),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModoTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing12),
          vertical: AppTheme.scale(context, AppTheme.spacing8),
        ),
        decoration: BoxDecoration(
          color: selected ? AppTheme.white : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radius10 - 2),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppTheme.black.withValues(alpha: 0.08),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : [],
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 13),
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppTheme.textPrimary : AppTheme.textTertiary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpressPriceSection() {
    final parsed = _parsedPrecioTotal;
    final hasValue = parsed != null && parsed > 0;
    return Container(
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '\$',
                style: AppTheme.displayTitle(
                  fontSize: AppTheme.scaleText(context, 28),
                  fontWeight: FontWeight.w700,
                  color: hasValue
                      ? AppTheme.successColor
                      : AppTheme.textTertiary,
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              Expanded(
                child: TextField(
                  controller: _precioTotalController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  textAlign: TextAlign.center,
                  style: AppTheme.displayTitle(
                    fontSize: AppTheme.scaleText(context, 34),
                    fontWeight: FontWeight.w800,
                    color: hasValue
                        ? AppTheme.successColor
                        : AppTheme.textPrimary,
                  ).copyWith(height: 1.1),
                  decoration: InputDecoration(
                    hintText: '0.00',
                    hintStyle: AppTheme.displayTitle(
                      fontSize: AppTheme.scaleText(context, 34),
                      fontWeight: FontWeight.w400,
                      color: AppTheme.overlayMedium,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  enabled: !_isSending,
                ),
              ),
            ],
          ),
          if (hasValue) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
            Text(
              'El cliente verá \$${parsed.toStringAsFixed(2)}',
              style: AppTheme.caption,
            ),
          ],
        ],
      ),
    );
  }

  /// Hoja con la foto y la descripción completa que envió el cliente en su
  /// pedido.
  void _showSolicitudDetalleSheet() {
    final descripcion = _solicitudDetail?.descripcion.trim() ?? '';
    _showBottomSheetContent(
      title: 'Foto y descripción del pedido',
      builder: (_) => Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_fotosSolicitud.isNotEmpty) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radius10),
                child: ImageCarousel(
                  imagenIds: _fotosSolicitud,
                  fetch: _solicitudService.getRequestImageBytes,
                  height: 200,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ],
            if (descripcion.isNotEmpty)
              Text(
                descripcion,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.textPrimary,
                  height: 1.4,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildProductsSection() {
    final hasProducts = _productosOferta.isNotEmpty;

    return Container(
      width: double.infinity,
      color: AppTheme.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing14),
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing10),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons.package,
                  size: AppTheme.scale(context, 15),
                  color: AppTheme.overlayStrong,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                Expanded(child: _sectionLabel('Productos')),
                if (hasProducts)
                  Text(
                    '${_productosOferta.length} ítem${_productosOferta.length == 1 ? '' : 's'}',
                    style: AppTheme.caption,
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.surfaceSubtle),
          if (hasProducts) ...[
            ListaProductosOferta(
              productos: _productosOferta,
              onEliminar: _eliminarProducto,
              onEditar: (index, producto) =>
                  _openProductSheet(index: index, initialProducto: producto),
            ),
            Divider(height: 1, color: AppTheme.surfaceSubtle),
            InkWell(
              onTap: _openProductSheet,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing16),
                  vertical: AppTheme.scale(context, AppTheme.spacing12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.plus,
                      size: AppTheme.icon16,
                      color: AppTheme.primaryColor,
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                    Text(
                      'Agregar otro producto',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 13),
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing24),
                AppTheme.scale(context, AppTheme.spacing24),
                AppTheme.scale(context, AppTheme.spacing24),
                AppTheme.scale(context, AppTheme.spacing20),
              ),
              child: Column(
                children: [
                  Container(
                    width: AppTheme.scale(context, 64),
                    height: AppTheme.scale(context, 64),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceSubtle,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.package,
                      size: AppTheme.scale(context, 30),
                      color: AppTheme.textTertiary,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                  const Text(
                    'Tu oferta aún no tiene productos',
                    textAlign: TextAlign.center,
                    style: AppTheme.label,
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
                  Text(
                    'Agrega los artículos con precio y cantidad\nque puedes ofrecer al cliente',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 13),
                      color: AppTheme.overlayMedium,
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
                  CustomButton(
                    text: 'Agregar producto',
                    onPressed: _openProductSheet,
                    leadingIcon: const Icon(
                      LucideIcons.plus,
                      size: AppTheme.icon18,
                      color: AppTheme.white,
                    ),
                  ),
                  if (_productosError) ...[
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing10),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.circleAlert,
                          size: AppTheme.icon14,
                          color: AppTheme.errorColor,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        Text(
                          'Agrega al menos un producto para continuar',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: AppTheme.errorColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMessageSection() {
    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing16),
        horizontal: AppTheme.scale(context, AppTheme.spacing14),
      ),
      child: TextFormField(
        controller: _mensajeController,
        maxLength: 140,
        maxLines: 5,
        minLines: 1,
        enabled: !_isSending,
        decoration: AppTheme.formInputDecoration(
          'Agrega un mensaje (opcional)',
          LucideIcons.messageSquareText,
        ).copyWith(alignLabelWithHint: true),
      ),
    );
  }

  /// Badge de estado (pendiente/listo) reutilizado por los encabezados de
  /// selección y por la sección de foto.
  Widget _buildStatusBadge({
    required bool satisfied,
    required String pendingLabel,
    required String doneLabel,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing8),
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      decoration: BoxDecoration(
        color: satisfied
            ? AppTheme.successBackground
            : AppTheme.warningBackground,
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            satisfied ? LucideIcons.checkCircle : LucideIcons.info,
            size: AppTheme.icon12,
            color: satisfied ? AppTheme.successColor : AppTheme.warningColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            satisfied ? doneLabel : pendingLabel,
            style: AppTheme.captionStrong.copyWith(
              fontWeight: FontWeight.w700,
              color: satisfied ? AppTheme.successColor : AppTheme.warningColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMultiSelectHeader(
    String question, {
    required bool satisfied,
    String pendingLabel = 'Elige al menos 1',
    String doneLabel = 'Listo',
    String? infoMessage,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        0,
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            question,
            style: AppTheme.bodySmall.copyWith(
              fontSize: AppTheme.scaleText(context, 15),
            ),
          ),
          if (infoMessage != null)
            Tooltip(
              message: infoMessage,
              triggerMode: TooltipTriggerMode.tap,
              showDuration: const Duration(seconds: 5),
              textStyle: AppTheme.caption.copyWith(color: AppTheme.white),
              padding: EdgeInsets.all(
                AppTheme.scale(context, AppTheme.spacing10),
              ),
              decoration: BoxDecoration(
                color: AppTheme.textPrimary,
                borderRadius: BorderRadius.circular(AppTheme.radius6),
              ),
              child: const Icon(
                LucideIcons.circleHelp,
                size: AppTheme.icon16,
                color: AppTheme.textTertiary,
              ),
            ),
          _buildStatusBadge(
            satisfied: satisfied,
            pendingLabel: pendingLabel,
            doneLabel: doneLabel,
          ),
        ],
      ),
    );
  }

  /// Con pago en el local, la entrega siempre es únicamente retiro en
  /// tienda -- se confirma en el momento en vez de apagarlo en silencio.
  Future<void> _handleSeleccionarPagoLocal() async {
    if (_ofreceEnvioDomicilio) {
      final continuar = await AppDialog.warn(
        context,
        title: '¿Cambiar a pago en el local?',
        message:
            'Descativar el envío a domicilio: con pago en el '
            'local, la entrega es únicamente retiro en tienda.',
        confirmLabel: 'Cambiar',
        confirmColor: AppTheme.primaryColor,
      );
      if (!continuar || !mounted) return;
    }
    _updateState(() {
      _aceptaPagoLocal = true;
      _aceptaTransferencia = false;
      _ofreceEnvioDomicilio = false;
    });
  }

  Widget _buildMetodoPagoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildMultiSelectHeader(
          '¿Tipo de pago?',
          satisfied: _aceptaPagoLocal || _aceptaTransferencia,
          pendingLabel: 'Elige uno',
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing16),
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildPaymentOptionCard(
                  icon: LucideIcons.banknote,
                  label: 'Pago en el local',
                  description: 'Tu cliente paga al retirar el producto',
                  selected: _aceptaPagoLocal,
                  onTap: _isSending ? null : _handleSeleccionarPagoLocal,
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
              Expanded(
                child: _buildPaymentOptionCard(
                  icon: LucideIcons.landmark,
                  label: 'Transferencia',
                  description: 'Tu cliente paga antes de recibir el producto',
                  selected: _aceptaTransferencia,
                  onTap: _isSending
                      ? null
                      : () => _updateState(() {
                          _aceptaTransferencia = true;
                          _aceptaPagoLocal = false;
                        }),
                ),
              ),
            ],
          ),
        ),
        if (_aceptaPagoLocal)
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing8),
              AppTheme.scale(context, AppTheme.spacing16),
              0,
            ),
            child: Text(
              'Con pago en el local, la entrega será únicamente retiro en '
              'tienda.',
              style: AppTheme.caption.copyWith(
                fontSize: AppTheme.scaleText(context, 14),
              ),
            ),
          ),
      ],
    );
  }

  /// Tarjeta grande y seleccionable para el tipo de pago -- reemplaza los
  /// chips pequeños que causaban confusión sobre cuál estaba activo.
  Widget _buildPaymentOptionCard({
    required IconData icon,
    required String label,
    required String description,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    final disabled = onTap == null;
    final iconColor = disabled
        ? AppTheme.textTertiary
        : (selected ? AppTheme.primaryColor : AppTheme.textSecondary);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing14),
          AppTheme.scale(context, AppTheme.spacing20),
          AppTheme.scale(context, AppTheme.spacing14),
          AppTheme.scale(context, AppTheme.spacing14),
        ),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryColor.withValues(alpha: 0.08)
              : AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
          border: Border.all(
            color: selected ? AppTheme.primaryColor : AppTheme.border,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing10),
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppTheme.primaryColor.withValues(alpha: 0.12)
                        : AppTheme.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: AppTheme.icon22, color: iconColor),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: AppTheme.bodyMedium.copyWith(
                      fontSize: AppTheme.scaleText(context, 16),
                      fontWeight: FontWeight.w700,
                      color: disabled
                          ? AppTheme.textTertiary
                          : AppTheme.textPrimary,
                    ),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: AppTheme.caption.copyWith(
                    fontSize: AppTheme.scaleText(context, 14),
                    color: disabled
                        ? AppTheme.textTertiary
                        : AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            if (selected)
              Positioned(
                top: -AppTheme.scale(context, AppTheme.spacing8),
                right: -AppTheme.scale(context, AppTheme.spacing8),
                child: Container(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing2),
                  ),
                  decoration: const BoxDecoration(
                    color: AppTheme.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LucideIcons.circleCheck,
                    size: AppTheme.icon18,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Fila para alternar un método de entrega -- switch en vez de chip
  /// porque acá ambos métodos pueden estar activos a la vez.
  Widget _buildEntregaToggleRow({
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    final disabled = onChanged == null;
    return Row(
      children: [
        Icon(
          icon,
          size: AppTheme.icon18,
          color: disabled ? AppTheme.textTertiary : AppTheme.textSecondary,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Expanded(
          child: Text(
            label,
            style: AppTheme.bodyMedium.copyWith(
              fontSize: AppTheme.scaleText(context, 16),
              color: disabled ? AppTheme.textTertiary : AppTheme.textPrimary,
            ),
          ),
        ),
        Switch(
          value: value,
          activeThumbColor: AppTheme.secondaryColor,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildLogisticaSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildMultiSelectHeader(
          '¿Modo de entrega?',
          satisfied: _ofreceRetiroTienda || _ofreceEnvioDomicilio,
          infoMessage:
              'Puedes ofrecer a tu cliente un único método de entrega o '
              'puedes ofrecer los dos métodos para hacer tu oferta más '
              'atractiva.',
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Retiro en el local: el toggle y su tiempo estimado van
              // juntos en un solo bloque.
              _buildEntregaToggleRow(
                icon: LucideIcons.store,
                label: 'Retiro en el local',
                value: _ofreceRetiroTienda,
                onChanged: _isSending
                    ? null
                    : (value) {
                        _updateState(() {
                          _ofreceRetiroTienda = value;

                          if (value && _ofreceEnvioDomicilio) {
                            _metodoEntregaExpandido = 'retiro';
                          }
                        });
                      },
              ),
              if (_ofreceRetiroTienda) ...[
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                _retiroExpandido
                    ? _buildDeliveryDetailsCard(
                        tintColor: AppTheme.purpleBackground.withValues(
                          alpha: 0.6,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '¿Tiempo de entrega?',
                              style: AppTheme.labelSmall.copyWith(
                                fontSize: AppTheme.scaleText(context, 15),
                              ),
                            ),
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing8,
                              ),
                            ),
                            _buildEtaChips(
                              selectedPreset: _retiroEtaPresetMinutos,
                              customSelected: _retiroEtaCustom,
                              customLabel: () {
                                final total = _minutosFromHorasMinutos(
                                  _retiroEtaHorasController,
                                  _retiroEtaMinutosController,
                                );
                                return total != null ? _etaLabel(total) : null;
                              }(),
                              onPresetSelected: (minutos) {
                                _updateState(() {
                                  _retiroEtaPresetMinutos = minutos;
                                  _retiroEtaCustom = false;
                                  _retiroEtaHorasController.clear();
                                  _retiroEtaMinutosController.clear();
                                });
                              },
                              onCustomSelected: () => _showCustomEtaSheet(
                                horasController: _retiroEtaHorasController,
                                minutosController: _retiroEtaMinutosController,
                                required: false,
                                onConfirm: () => _updateState(() {
                                  _retiroEtaPresetMinutos = null;
                                  _retiroEtaCustom = true;
                                }),
                              ),
                            ),
                            // Confirmación en texto plano de lo que quedó
                            // elegido -- no depende de notar cuál chip
                            // tiene el color distinto.
                            if (_minutosRetiroTienda != null) ...[
                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing8,
                                ),
                              ),
                              Text(
                                'Tiempo de entrega: '
                                '${_etaLabel(_minutosRetiroTienda!)}',
                                style: AppTheme.labelSmall.copyWith(
                                  fontSize: AppTheme.scaleText(context, 16),
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryColor,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    : _buildDeliveryCollapsedSummary(
                        detalle: _minutosRetiroTienda != null
                            ? _etaLabel(_minutosRetiroTienda!)
                            : 'Toca para configurar el tiempo',
                        tintColor: AppTheme.purpleBackground.withValues(
                          alpha: 0.6,
                        ),
                        onTap: () => _updateState(
                          () => _metodoEntregaExpandido = 'retiro',
                        ),
                      ),
              ],
              Divider(
                height: AppTheme.scale(context, AppTheme.spacing24),
                color: AppTheme.border,
              ),

              _buildEntregaToggleRow(
                icon: LucideIcons.truck,
                label: 'Envío a domicilio',
                value: _ofreceEnvioDomicilio,
                onChanged: (_isSending || _aceptaPagoLocal)
                    ? null
                    : (value) {
                        _updateState(() {
                          _ofreceEnvioDomicilio = value;
                          if (value && _ofreceRetiroTienda) {
                            _metodoEntregaExpandido = 'domicilio';
                          }
                        });
                      },
              ),
              if (_aceptaPagoLocal)
                Padding(
                  padding: EdgeInsets.only(
                    top: AppTheme.scale(context, AppTheme.spacing6),
                  ),
                  child: Text(
                    'No disponible: Con pago en el local la entrega es en el local.',
                    style: AppTheme.caption.copyWith(
                      fontSize: AppTheme.scaleText(context, 14),
                    ),
                  ),
                ),
              if (_ofreceEnvioDomicilio && !_aceptaPagoLocal) ...[
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                _domicilioExpandido
                    ? _buildDeliveryDetailsCard(
                        tintColor: AppTheme.infoBackground.withValues(
                          alpha: 0.6,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_distanciaEstimada?.distanciaKm != null) ...[
                              Text(
                                _distanciaBannerTexto(),
                                style: AppTheme.captionStrong.copyWith(
                                  fontSize: AppTheme.scaleText(context, 18),
                                ),
                              ),
                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing12,
                                ),
                              ),
                            ],
                            Text(
                              '¿Tiempo de entrega?',
                              style: AppTheme.labelSmall.copyWith(
                                fontSize: AppTheme.scaleText(context, 15),
                              ),
                            ),
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing8,
                              ),
                            ),
                            _buildEtaChips(
                              selectedPreset: _domicilioEtaPresetMinutos,
                              customSelected: _domicilioEtaCustom,
                              customLabel: () {
                                final total = _minutosFromHorasMinutos(
                                  _domicilioEtaHorasController,
                                  _domicilioEtaMinutosController,
                                );
                                return total != null ? _etaLabel(total) : null;
                              }(),
                              onPresetSelected: (minutos) {
                                _updateState(() {
                                  _domicilioEtaPresetMinutos = minutos;
                                  _domicilioEtaCustom = false;
                                  _domicilioEtaHorasController.clear();
                                  _domicilioEtaMinutosController.clear();
                                });
                              },
                              onCustomSelected: () => _showCustomEtaSheet(
                                horasController: _domicilioEtaHorasController,
                                minutosController:
                                    _domicilioEtaMinutosController,
                                required: true,
                                onConfirm: () => _updateState(() {
                                  _domicilioEtaPresetMinutos = null;
                                  _domicilioEtaCustom = true;
                                }),
                              ),
                            ),
                            // Confirmación en texto plano de lo que quedó
                            // elegido -- no depende de notar cuál chip
                            // tiene el color distinto.
                            if (_minutosEntregaDomicilio != null) ...[
                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing8,
                                ),
                              ),
                              Text(
                                'Tiempo de entrega: '
                                '${_etaLabel(_minutosEntregaDomicilio!)}',
                                style: AppTheme.labelSmall.copyWith(
                                  fontSize: AppTheme.scaleText(context, 16),
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryColor,
                                ),
                              ),
                            ],
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing12,
                              ),
                            ),
                            Text(
                              'Costo de envío',
                              style: AppTheme.labelSmall.copyWith(
                                fontSize: AppTheme.scaleText(context, 15),
                              ),
                            ),
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing8,
                              ),
                            ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  '\$',
                                  style: AppTheme.displayTitle(
                                    fontSize: AppTheme.scaleText(context, 28),
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.infoColor,
                                  ),
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                                Expanded(
                                  child: TextFormField(
                                    controller: _costoEnvioController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9.,]'),
                                      ),
                                      _DecimalInputFormatter(maxDecimals: 2),
                                    ],
                                    enabled: !_isSending,
                                    textAlign: TextAlign.center,
                                    style: AppTheme.displayTitle(
                                      fontSize: AppTheme.scaleText(context, 34),
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.infoColor,
                                    ).copyWith(height: 1.1),
                                    decoration: InputDecoration(
                                      hintText: '0.00',
                                      hintStyle: AppTheme.displayTitle(
                                        fontSize: AppTheme.scaleText(
                                          context,
                                          34,
                                        ),
                                        fontWeight: FontWeight.w400,
                                        color: AppTheme.overlayMedium,
                                      ),
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    validator: (v) {
                                      if (!_ofreceEnvioDomicilio) return null;
                                      final raw =
                                          v?.trim().replaceAll(',', '.') ?? '';
                                      if (raw.isEmpty) {
                                        return 'Ingresa el costo (0 si es gratis)';
                                      }
                                      if (!RegExp(
                                        r'^\d+(\.\d{1,2})?$',
                                      ).hasMatch(raw)) {
                                        return 'Formato inválido (ej. 2.50)';
                                      }
                                      final parsed = double.tryParse(raw);
                                      if (parsed == null || parsed < 0) {
                                        return 'No puede ser negativo';
                                      }
                                      if (parsed > 9999.99) {
                                        return 'Valor demasiado alto';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                              ],
                            ),
                            if (_parsedCostoEnvio == 0)
                              Padding(
                                padding: EdgeInsets.only(
                                  top: AppTheme.scale(
                                    context,
                                    AppTheme.spacing6,
                                  ),
                                ),
                                child: Text(
                                  'El envío gratis hace tu oferta más atractiva',
                                  style: AppTheme.caption.copyWith(
                                    color: AppTheme.successColor,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      )
                    : _buildDeliveryCollapsedSummary(
                        detalle: _domicilioResumenTexto(),
                        tintColor: AppTheme.infoBackground.withValues(
                          alpha: 0.6,
                        ),
                        onTap: () => _updateState(
                          () => _metodoEntregaExpandido = 'domicilio',
                        ),
                      ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _distanciaBannerTexto() {
    final km = _distanciaEstimada?.distanciaKm;
    if (km == null) return '';
    final aprox = _distanciaEstimada?.modoCalculo == 'haversine'
        ? ' (aprox.)'
        : '';
    return 'El cliente está a ${_formatCompactNumber(km)} km de tu local$aprox';
  }

  Widget _buildDeliveryDetailsCard({
    required Widget child,
    required Color tintColor,
  }) {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing14)),
      decoration: BoxDecoration(
        color: tintColor,
        borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
        border: Border.all(color: AppTheme.border),
      ),
      child: child,
    );
  }

  /// "Envío a domicilio" combina tiempo y costo en el resumen colapsado --
  /// si no se llenó ninguno, invita a tocar en vez de mostrar algo vacío.
  String _domicilioResumenTexto() {
    final eta = _minutosEntregaDomicilio;
    final costo = _parsedCostoEnvio;
    final partes = [
      if (eta != null) _etaLabel(eta),
      if (costo != null) '\$${costo.toStringAsFixed(2)}',
    ];
    return partes.isEmpty
        ? 'Toca para configurar tiempo y costo'
        : partes.join(' · ');
  }

  Widget _buildDeliveryCollapsedSummary({
    required String detalle,
    required VoidCallback onTap,
    required Color tintColor,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing14),
          vertical: AppTheme.scale(context, AppTheme.spacing12),
        ),
        decoration: BoxDecoration(
          color: tintColor,
          borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                detalle,
                style: AppTheme.bodySmall.copyWith(
                  fontSize: AppTheme.scaleText(context, 18),
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
            Icon(
              LucideIcons.chevronDown,
              size: AppTheme.icon18,
              color: AppTheme.textTertiary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEtaChips({
    required int? selectedPreset,
    required bool customSelected,
    String? customLabel,
    required ValueChanged<int> onPresetSelected,
    required VoidCallback onCustomSelected,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final minutos in _etaPresetsMinutos)
          _buildEtaChip(
            label: _etaLabel(minutos),
            selected: selectedPreset == minutos,
            onTap: () => onPresetSelected(minutos),
          ),
        _buildEtaChip(
          // Con un valor personalizado ya confirmado, el chip muestra el
          // resultado (ej. "2 horas") en vez del literal "Otro" -- para
          // que el tiempo elegido tenga la misma jerarquía visual que los
          // demás chips en vez de perderse en un campo aparte.
          label: customSelected && customLabel != null ? customLabel : 'Otro',
          selected: customSelected,
          onTap: onCustomSelected,
        ),
      ],
    );
  }

  Widget _buildEtaChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _isSending ? null : onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing14),
          vertical: AppTheme.scale(context, AppTheme.spacing8),
        ),
        decoration: BoxDecoration(
          // Relleno sólido (no solo contorno) para que el chip elegido
          // contraste de verdad: el rojo ya se usa en el resto de la
          // pantalla (Transferencia, Aceptar), así que un tinte de 10% de
          // opacidad se perdía entre tanto elemento con el mismo color.
          color: selected ? AppTheme.primaryColor : AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: Border.all(
            color: selected ? AppTheme.primaryColor : AppTheme.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 18),
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppTheme.white : AppTheme.overlayStrong,
          ),
        ),
      ),
    );
  }

  /// Tiempo estimado personalizado en horas + minutos por separado, para
  /// no obligar al proveedor a convertir minutos a fracción de hora.
  Widget _buildCustomEtaField({
    required TextEditingController horasController,
    required TextEditingController minutosController,
    bool required = false,
  }) {
    String? validateHoras(String? v) {
      final horas = int.tryParse(horasController.text.trim()) ?? 0;
      final minutos = int.tryParse(minutosController.text.trim()) ?? 0;
      if (required && horas == 0 && minutos == 0) {
        return 'Ingresa el tiempo estimado';
      }
      return null;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: horasController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
              _MaxValueInputFormatter(720),
            ],
            enabled: !_isSending,
            decoration: AppTheme.formInputDecoration('Horas', LucideIcons.timer)
                .copyWith(
                  hintText: '0',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing9),
                    vertical: AppTheme.scale(context, AppTheme.spacing4),
                  ),
                ),
            validator: validateHoras,
          ),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
        Expanded(
          child: TextFormField(
            controller: minutosController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
              _MaxValueInputFormatter(59),
            ],
            enabled: !_isSending,
            decoration: AppTheme.formInputDecoration('Min', LucideIcons.timer)
                .copyWith(
                  hintText: '0',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing9),
                    vertical: AppTheme.scale(context, AppTheme.spacing4),
                  ),
                ),
          ),
        ),
      ],
    );
  }

  /// Hoja para configurar el tiempo de entrega "Otro" (horas + minutos).
  /// A diferencia de mostrar los campos sueltos dentro de la tarjeta, acá
  /// el valor solo se confirma al tocar "Confirmar" -- si el proveedor
  /// cierra la hoja sin confirmar, la selección de chips queda como estaba.
  Future<void> _showCustomEtaSheet({
    required TextEditingController horasController,
    required TextEditingController minutosController,
    required bool required,
    required VoidCallback onConfirm,
  }) async {
    // Los campos de la hoja son los mismos controllers que lee el chip de
    // afuera (no una copia): si se escribe algo nuevo sobre un valor
    // personalizado ya confirmado y se cierra la hoja sin tocar
    // "Confirmar" (back, swipe, tap afuera), hay que devolver el texto
    // original o el próximo rebuild del formulario lo muestra como si se
    // hubiera confirmado.
    final horasOriginal = horasController.text;
    final minutosOriginal = minutosController.text;
    var confirmado = false;
    String? errorText;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
              ),
              child: AppBottomSheet(
                title: 'Tiempo de entrega personalizado',
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppTheme.scale(context, AppTheme.spacing16),
                    AppTheme.scale(context, AppTheme.spacing8),
                    AppTheme.scale(context, AppTheme.spacing16),
                    AppTheme.scale(context, AppTheme.spacing16),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildCustomEtaField(
                        horasController: horasController,
                        minutosController: minutosController,
                      ),
                      if (errorText != null) ...[
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing6),
                        ),
                        Text(
                          errorText!,
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 13),
                            color: AppTheme.errorColor,
                          ),
                        ),
                      ],
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing16),
                      ),
                      CustomButton(
                        text: 'Confirmar',
                        onPressed: () {
                          final total = _minutosFromHorasMinutos(
                            horasController,
                            minutosController,
                          );
                          if (required && (total == null || total <= 0)) {
                            setSheetState(
                              () => errorText = 'Ingresa el tiempo estimado',
                            );
                            return;
                          }
                          confirmado = true;
                          onConfirm();
                          Navigator.of(sheetContext).pop();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    if (!confirmado) {
      horasController.text = horasOriginal;
      minutosController.text = minutosOriginal;
    }
  }

  // Aviso cuando el local no tiene coordenadas registradas: no bloquea la
  // oferta, solo informa que aparecerá al final de la lista del cliente.
  Widget _buildReadinessBanner() {
    const color = AppTheme.warningColor;

    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.mapPinOff, size: AppTheme.icon20, color: color),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              Expanded(
                child: Text(
                  'Tu local no tiene ubicación con coordenadas: tu oferta '
                  'aparecerá al final de la lista del cliente.',
                  style: AppTheme.bodySmall.copyWith(
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            'Actualiza la dirección de tu local en tu perfil para mejorar '
            'tu posición.',
            style: AppTheme.caption,
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text.toUpperCase(),
      style: AppTheme.overline.copyWith(color: AppTheme.overlayStrong),
    );
  }
}

/// Previene formatos inválidos como "1..5", "1,,2", o más decimales del permitido.
class _DecimalInputFormatter extends TextInputFormatter {
  final int maxDecimals;
  _DecimalInputFormatter({required this.maxDecimals});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.replaceAll(',', '.');
    // Permitir vacío o número en progreso (ej. "1.", "0.")
    final valid = RegExp(r'^\d*\.?\d{0,' + maxDecimals.toString() + r'}$');
    if (valid.hasMatch(text)) {
      return newValue.copyWith(text: text);
    }
    return oldValue;
  }
}

/// Evita que se escriba un valor entero mayor a [max] (ej. minutos 0-59).
class _MaxValueInputFormatter extends TextInputFormatter {
  final int max;
  _MaxValueInputFormatter(this.max);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final parsed = int.tryParse(newValue.text);
    if (parsed == null || parsed > max) return oldValue;
    return newValue;
  }
}
