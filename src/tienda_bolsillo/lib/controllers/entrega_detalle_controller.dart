import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/cliente_model.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/entrega_detalle_seed.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/models/proveedor_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/calificacion_service.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/image_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class EntregaDetalleController extends ChangeNotifier {
  final int transaccionId;
  final EntregaDetalleSeed? seed;
  final SessionService _session;
  final TransaccionService _transaccionService;
  final OfertaService _ofertaService;
  final SolicitudService _solicitudService;
  final ClienteService _clienteService;
  final ProveedorService _proveedorService;
  final CalificacionService _calificacionService;
  final ImageService _imageService;

  EntregaDetalleController({
    required this.transaccionId,
    this.seed,
    SessionService? session,
    TransaccionService? transaccionService,
    OfertaService? ofertaService,
    SolicitudService? solicitudService,
    ClienteService? clienteService,
    ProveedorService? proveedorService,
    CalificacionService? calificacionService,
    ImageService? imageService,
  }) : _session = session ?? SessionService(),
       _transaccionService = transaccionService ?? TransaccionService(),
       _ofertaService = ofertaService ?? OfertaService(),
       _solicitudService = solicitudService ?? SolicitudService(),
       _clienteService = clienteService ?? ClienteService(),
       _proveedorService = proveedorService ?? ProveedorService(),
       _calificacionService = calificacionService ?? CalificacionService(),
       _imageService = imageService ?? ImageService() {
    _titulo = seed?.titulo ?? '';
    _counterpartName = seed?.counterpartName ?? '';
  }

  TransaccionResponse? _transaccion;
  OfertaResponse? _oferta;
  OfertaOrdenada? _ofertaDetalleLlamada;
  String _titulo = '';
  String _counterpartName = '';
  Uint8List? _counterpartAvatarBytes;
  int? _providerUserId;
  bool _initialLoading = true;
  bool _processingAction = false;
  bool _loadingChat = false;
  bool _disposed = false;

  /// Casi todos los métodos de este controller hacen notifyListeners()
  /// después de un await (pull-to-refresh, cargar/validar/anular, el fetch
  /// del avatar disparado con unawaited) -- si la pantalla dueña se cierra
  /// mientras la petición sigue en vuelo (pull-to-refresh + volver atrás,
  /// tocar Validar y salir antes de que responda el servidor, etc.), el
  /// ChangeNotifier ya está disposed y notifyListeners() explota. Este
  /// helper reemplaza todas esas llamadas.
  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  String? _errorMessage;
  Uint8List? _comprobanteImageBytes;
  String? _proformaPdfPath;
  bool _loadingComprobanteImage = false;
  bool _hasRated = false;

  TransaccionResponse? get transaccion => _transaccion;
  OfertaResponse? get oferta => _oferta;
  OfertaOrdenada? get ofertaDetalleLlamada => _ofertaDetalleLlamada;
  String get titulo => _titulo.isNotEmpty ? _titulo : 'Entrega #$transaccionId';
  String get counterpartName => _counterpartName.isNotEmpty
      ? _counterpartName
      : (_isProveedor ? 'Cliente' : 'Negocio');
  Uint8List? get counterpartAvatarBytes => _counterpartAvatarBytes;
  int? get providerUserId => _providerUserId;
  bool get initialLoading => _initialLoading;
  bool get processingAction => _processingAction;
  bool get loadingChat => _loadingChat;
  String? get errorMessage => _errorMessage;
  Uint8List? get comprobanteImageBytes => _comprobanteImageBytes;

  /// Todas las fotos de la oferta, en orden -- se cae a `imagenId`
  /// (portada) si la lista viene vacía (ofertas de antes de multi-imagen).
  List<String> get ofertaImagenIds {
    final oferta = _oferta;
    if (oferta == null) return const [];
    if (oferta.imagenesIds.isNotEmpty) return oferta.imagenesIds;
    return oferta.imagenId != null ? [oferta.imagenId!] : const [];
  }

  Future<Uint8List> fetchOfertaImageBytes(String imagenId) =>
      _ofertaService.getOfferImageBytes(imagenId);

  String? get proformaPdfPath => _proformaPdfPath;
  bool get loadingComprobanteImage => _loadingComprobanteImage;
  bool get hasRated => _hasRated;

  bool get _isProveedor => _session.isProveedor;
  bool get _isCliente => _session.isClienteFinal;
  bool get isProveedor => _isProveedor;
  bool get isCliente => _isCliente;
  bool get hasOrder => _transaccion?.ordenId != null;
  String get counterpartLabel => _isProveedor ? 'Cliente' : 'Negocio';

  /// El proveedor puede validar/rechazar el comprobante solo mientras la
  /// transacción está pendiente y ya se cargó la imagen del cliente.
  bool get canValidarComprobante =>
      _isProveedor &&
      _transaccion?.estado == EstadoTransaccion.pendiente &&
      _comprobanteImageBytes != null;

  bool get canClientConfirm {
    final entrega = _transaccion?.entrega;
    return _isCliente &&
        _transaccion?.estado == EstadoTransaccion.validada &&
        entrega != null &&
        (entrega.status == DeliveryStatus.readyForPickup ||
            entrega.status == DeliveryStatus.inTransit ||
            // Ya registrada por el proveedor: confirmar cierra el pedido sin
            // esperar a que venza la ventana de reclamo.
            entrega.status == DeliveryStatus.delivered);
  }

  /// El proveedor cierra la entrega con el código del cliente, y solo desde
  /// los estados en que el pedido ya salió de sus manos.
  bool get canProviderRegister {
    final entrega = _transaccion?.entrega;
    return _isProveedor &&
        _transaccion?.estado == EstadoTransaccion.validada &&
        entrega != null &&
        (entrega.status == DeliveryStatus.readyForPickup ||
            entrega.status == DeliveryStatus.inTransit);
  }

  /// El cliente solo puede reclamar sobre algo ya registrado como entregado.
  bool get canClientDispute =>
      _isCliente && _transaccion?.entrega?.status == DeliveryStatus.delivered;

  /// Código que el cliente le muestra al proveedor al recibir.
  String? get codigoParaMostrar =>
      _transaccion?.codigoVerificacion ??
      _transaccion?.entrega?.confirmationCode;

  Future<bool> registrarEntrega({String? codigo, String? observaciones}) async {
    return _ejecutarAccion(
      () => _transaccionService.registrarEntrega(
        transaccionId,
        codigoConfirmacion: codigo,
        observaciones: observaciones,
      ),
    );
  }

  /// Con el reclamo abierto, el cliente puede darlo por resuelto él mismo
  /// sin esperar a soporte.
  bool get canClientWithdrawDispute =>
      _isCliente && _transaccion?.entrega?.status == DeliveryStatus.disputed;

  Future<bool> retirarDisputa() async {
    return _ejecutarAccion(
      () => _transaccionService.retirarDisputa(transaccionId),
    );
  }

  Future<bool> abrirDisputa(String motivo) async {
    return _ejecutarAccion(
      () => _transaccionService.abrirDisputa(transaccionId, motivo: motivo),
    );
  }

  /// Registrar y reclamar comparten el ciclo: bloquear la UI, aplicar la
  /// transacción devuelta y desbloquear pase lo que pase.
  Future<bool> _ejecutarAccion(
    Future<TransaccionResponse> Function() accion,
  ) async {
    _processingAction = true;
    _errorMessage = null;
    _safeNotify();
    try {
      _applyTransaccion(await accion());
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'No se pudo completar la acción.';
      return false;
    } finally {
      _processingAction = false;
      _safeNotify();
    }
  }

  Future<bool> load() async {
    _initialLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final tx = await _transaccionService.getTransaccionById(transaccionId);
      _applyTransaccion(tx);

      await Future.wait([
        _loadOfertaForCurrentTransaccion(),
        _resolveCounterpartNameIfNeeded(),
        _refreshHasRated(tx),
      ]);
      unawaited(_loadComprobanteOrOfertaImage());

      _errorMessage = null;
      return true;
    } catch (e) {
      _transaccion = null;
      _oferta = null;
      _providerUserId = null;
      _errorMessage = AppErrorMessages.fromException(e);
      return false;
    } finally {
      _initialLoading = false;
      _safeNotify();
    }
  }

  Future<bool> refresh() async {
    _errorMessage = null;
    _safeNotify();

    try {
      final tx = await _transaccionService.getTransaccionById(transaccionId);
      final oldStatus = _transaccion?.entrega?.status;
      _applyTransaccion(tx);

      await Future.wait([
        _loadOfertaForCurrentTransaccion(),
        _resolveCounterpartNameIfNeeded(force: seed == null),
        _refreshHasRated(tx),
      ]);
      await _loadComprobanteOrOfertaImage();

      // Si cambió a completada con la pantalla abierta y no calificó,
      // dispara "Calificar ahora" (antes solo pasaba para el proveedor).
      if (oldStatus != DeliveryStatus.completed &&
          tx.entrega?.status == DeliveryStatus.completed &&
          !_hasRated) {
        _shouldNavigateToRating = true;
      }

      _errorMessage = null;
      _safeNotify();
      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      _safeNotify();
      return false;
    }
  }

  bool _shouldNavigateToRating = false;
  bool get shouldNavigateToRating => _shouldNavigateToRating;

  void consumedRatingNavigation() {
    _shouldNavigateToRating = false;
  }

  Future<bool> actualizarEntregaEstado(
    DeliveryStatus estado, {
    String? observaciones,
  }) async {
    _processingAction = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final updated = await _transaccionService.actualizarEntregaEstado(
        transaccionId,
        EntregaEstadoUpdateRequest(
          estado: estado,
          observaciones: observaciones,
        ),
      );
      _applyTransaccion(updated);
      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      return false;
    } finally {
      _processingAction = false;
      _safeNotify();
    }
  }

  /// Valida el comprobante de transferencia (acción exclusiva del
  /// proveedor).
  Future<bool> validarComprobante() async {
    _processingAction = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final updated = await _transaccionService.validarTransaccion(
        transaccionId,
      );
      _applyTransaccion(updated);
      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      return false;
    } finally {
      _processingAction = false;
      _safeNotify();
    }
  }

  /// Anula el comprobante de transferencia (acción exclusiva del
  /// proveedor, irreversible), mismo endpoint que Cobros.
  Future<bool> anularComprobante({required String motivo, String? nota}) async {
    _processingAction = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final updated = await _transaccionService.anularTransaccion(
        transaccionId,
        motivo: motivo,
        nota: nota,
      );
      _applyTransaccion(updated);
      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      return false;
    } finally {
      _processingAction = false;
      _safeNotify();
    }
  }

  Future<bool> confirmarEntrega() async {
    _processingAction = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final updated = await _transaccionService.confirmarEntrega(transaccionId);
      _applyTransaccion(updated);
      return true;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      return false;
    } finally {
      _processingAction = false;
      _safeNotify();
    }
  }

  Future<T?> runChatAction<T>(Future<T?> Function() action) async {
    if (_loadingChat) return null;
    _loadingChat = true;
    _safeNotify();
    try {
      return await action();
    } finally {
      _loadingChat = false;
      _safeNotify();
    }
  }

  Future<int?> ensureCallContext() async {
    if (_providerUserId != null) return _providerUserId;

    final tx = _transaccion;
    if (tx == null || tx.ordenId == null || !_isCliente) return null;

    await _loadOfertaForCurrentTransaccion();
    final oferta = _oferta;
    if (oferta == null) return null;

    try {
      final detalle = await _solicitudService.getRequestOfferDetail(
        oferta.solicitudId,
        oferta.id,
      );
      _ofertaDetalleLlamada = detalle;
      _providerUserId = detalle.proveedor?.usuarioId;
      if (_counterpartName.isEmpty || _counterpartName == 'Negocio') {
        _counterpartName =
            detalle.proveedor?.nombreComercial ??
            detalle.proveedor?.razonSocial ??
            'Negocio';
      }
      _safeNotify();
      return _providerUserId;
    } catch (_) {
      return null;
    }
  }

  void _applyTransaccion(TransaccionResponse transaccion) {
    _transaccion = transaccion;
    _titulo = _resolveTitulo(transaccion);
  }

  /// Solo consulta si ya se calificó cuando la entrega está completada —
  /// antes de eso la pregunta no aplica y evita una llamada innecesaria.
  Future<void> _refreshHasRated(TransaccionResponse transaccion) async {
    if (transaccion.entrega?.status != DeliveryStatus.completed) {
      _hasRated = false;
      return;
    }
    try {
      _hasRated = await _calificacionService.hasRatedTransaction(transaccionId);
    } catch (_) {
      // Si falla la consulta, no bloquear el resto de la carga: se vuelve a
      // intentar en el próximo refresh().
    }
  }

  Future<void> _loadOfertaForCurrentTransaccion() async {
    final ordenId = _transaccion?.ordenId;
    if (ordenId == null) {
      _oferta = null;
      return;
    }

    try {
      _oferta = await _ofertaService.getOfferById(ordenId);
    } catch (_) {
      _oferta = null;
    }
  }

  /// Carga la imagen del comprobante; si no hay (pago en el local), cae a
  /// la foto de la oferta, y si esa tampoco tiene, a la proforma en PDF.
  Future<void> _loadComprobanteOrOfertaImage() async {
    _loadingComprobanteImage = true;
    _safeNotify();

    try {
      _comprobanteImageBytes = await _transaccionService
          .getTransaccionImagenBytes(transaccionId);

      // Las fotos de la oferta se sirven directo del getter bajo demanda
      // -- solo la proforma en PDF necesita descarga anticipada acá.
      if (_comprobanteImageBytes == null &&
          ofertaImagenIds.isEmpty &&
          (_oferta?.tieneProforma ?? false)) {
        try {
          _proformaPdfPath = await _descargarProformaTemp(_oferta!.id);
        } catch (_) {
          _proformaPdfPath = null;
        }
      }
    } finally {
      _loadingComprobanteImage = false;
      _safeNotify();
    }
  }

  Future<String> _descargarProformaTemp(int ofertaId) async {
    final bytes = await _ofertaService.getOfferProformaBytes(ofertaId);
    final dir = await Directory.systemTemp.createTemp('proforma_entrega_');
    final file = File('${dir.path}/proforma_$ofertaId.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> _resolveCounterpartNameIfNeeded({bool force = false}) async {
    final seedCounterpartName = seed?.counterpartName?.trim();
    if (!force &&
        seedCounterpartName != null &&
        seedCounterpartName.isNotEmpty) {
      _counterpartName = seedCounterpartName;
      return;
    }

    final tx = _transaccion;
    if (tx == null) return;

    try {
      if (_isProveedor) {
        final cliente = await _clienteService.getCustomerById(tx.clienteId);
        _counterpartName = _clienteNombre(cliente);
      } else {
        final proveedor = await _proveedorService.getProviderById(
          tx.proveedorId,
        );
        _counterpartName = _proveedorNombre(proveedor);
        if (proveedor.fotoPerfilId != null) {
          unawaited(_loadCounterpartAvatar(proveedor.fotoPerfilId!));
        }
      }
    } catch (_) {
      if (_counterpartName.isEmpty) {
        _counterpartName = _isProveedor ? 'Cliente' : 'Negocio';
      }
    }
  }

  // Foto de perfil del negocio — reemplaza el ícono genérico de edificio
  // en el header, igual que en la tarjeta de "Paga".
  Future<void> _loadCounterpartAvatar(String fotoPerfilId) async {
    try {
      _counterpartAvatarBytes = await _imageService.getImageBytes(fotoPerfilId);
      _safeNotify();
    } catch (_) {}
  }

  String _resolveTitulo(TransaccionResponse transaccion) {
    final seedTitle = seed?.titulo.trim();
    if (seedTitle != null && seedTitle.isNotEmpty) return seedTitle;

    final addressTitle = transaccion.entrega?.deliveryAddress?['titulo']
        ?.toString()
        .trim();
    if (addressTitle != null && addressTitle.isNotEmpty) {
      return addressTitle;
    }

    return 'Entrega #${transaccion.id}';
  }

  String _clienteNombre(ClientePublicResponse cliente) {
    return cliente.nombreCompleto;
  }

  String _proveedorNombre(ProveedorResponse proveedor) {
    return proveedor.nombreComercial ??
        proveedor.razonSocial ??
        proveedor.nombreCompleto;
  }

  @override
  void dispose() {
    _disposed = true;
    _transaccionService.dispose();
    _ofertaService.dispose();
    _solicitudService.dispose();
    _clienteService.dispose();
    _proveedorService.dispose();
    _calificacionService.dispose();
    _imageService.dispose();
    super.dispose();
  }
}
