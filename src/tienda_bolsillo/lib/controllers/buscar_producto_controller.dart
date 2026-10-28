import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/service/app_config_service.dart';
import 'package:tienda_bolsillo/service/client_address_service.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class BuscarProductoController extends ChangeNotifier {
  final SolicitudService _solicitudService;
  final ClientAddressService _clientAddressService;
  final SolicitudResponse? _solicitudEditar;

  // Pueden resolver después de que la pantalla ya se cerró -- sin este
  // guard, notifyListeners() revienta con "used after being disposed".
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  String _descripcion = '';
  int _cantidad = 1;

  /// Fotos elegidas en esta sesión del formulario, en el orden en que se
  /// van a publicar. La primera es la portada.
  final List<CompressedImage> _fotos = [];

  /// Fotos que la solicitud ya tenía, para el modo edición. Se reemplazan
  /// enteras o se quitan una por una con [quitarFotoExistente].
  List<Uint8List> _fotosExistentes = [];

  /// `true` recién cuando termina de cargar la primera vez -- mientras
  /// tanto [hasExistingPhoto] se apoya en el `imagenId` del snapshot.
  bool _fotosExistentesCargadas = false;

  /// El cliente quitó al menos una foto ya guardada: `actualizarSolicitud`
  /// manda el resto en base64 en vez de `null` ("dejar las fotos intactas").
  bool _fotosExistentesModificadas = false;

  // Ubicación del pedido: la marca el cliente en el mapa, no el GPS del
  // equipo (que ancla al cliente de viaje a donde está parado).
  double? _latitud;
  double? _longitud;
  String _referenciaEntrega = '';
  String _callePrincipal = '';
  String _calleSecundaria = '';
  String _numeroCasa = '';

  // Sugerencia inicial para centrar el mapa; nunca se usa como ubicación del
  // pedido por sí sola.
  double? _gpsLat;
  double? _gpsLon;

  DateTime? _fechaExpiracion;

  TipoSolicitudEnum _tipoSolicitud = TipoSolicitudEnum.producto;
  List<CategoriaOption> _categorias = [];
  Set<int> _categoriasSeleccionadas = {};
  String _categoriaOtro = '';

  ClienteDireccionModel? _direccionSeleccionada;

  /// Solo las que tienen punto en el mapa: elegir una de acá evita abrir el
  /// selector de mapa por completo.
  List<ClienteDireccionModel> _direccionesGuardadas = [];

  bool _isLoading = false;
  bool _isObtainingLocation = false;
  bool _isLoadingCategorias = false;
  String? _errorMessage;
  String? _successMessage;

  bool _loadingExistingPhoto = false;
  int _maxFotos = 10;

  final int? _categoriaInicial;

  BuscarProductoController({
    required SolicitudService solicitudService,
    ClientAddressService? clientAddressService,
    SolicitudResponse? solicitudEditar,
    int? categoriaInicial,
  }) : _solicitudService = solicitudService,
       _clientAddressService = clientAddressService ?? ClientAddressService(),
       _solicitudEditar = solicitudEditar,
       _categoriaInicial = categoriaInicial {
    if (solicitudEditar != null) {
      _descripcion = solicitudEditar.descripcion;
      _latitud = solicitudEditar.latitud;
      _longitud = solicitudEditar.longitud;
      _fechaExpiracion = solicitudEditar.fechaExpiracion;
      _categoriaOtro = solicitudEditar.categoriaOtro ?? '';
      _tipoSolicitud = solicitudEditar.tipoSolicitud == TipoSolicitudEnum.otro
          ? TipoSolicitudEnum.producto
          : solicitudEditar.tipoSolicitud;

      final destino = solicitudEditar.direccionEntrega;
      if (destino != null) {
        _referenciaEntrega = destino.referencia;
        _callePrincipal = destino.callePrincipal ?? '';
        _calleSecundaria = destino.calleSecundaria ?? '';
        _numeroCasa = destino.numeroCasa ?? '';
      }
    }
  }

  String get descripcion => _descripcion;
  int get cantidad => _cantidad;
  List<CompressedImage> get fotos => List.unmodifiable(_fotos);
  List<Uint8List> get fotosExistentes => List.unmodifiable(_fotosExistentes);
  double? get latitud => _latitud;
  double? get longitud => _longitud;
  double? get gpsLat => _gpsLat;
  double? get gpsLon => _gpsLon;
  String get referenciaEntrega => _referenciaEntrega;
  String get callePrincipal => _callePrincipal;
  String get calleSecundaria => _calleSecundaria;
  String get numeroCasa => _numeroCasa;
  DateTime? get fechaExpiracion => _fechaExpiracion;
  TipoSolicitudEnum get tipoSolicitud => _tipoSolicitud;
  bool get isLoading => _isLoading;
  bool get isObtainingLocation => _isObtainingLocation;
  bool get isLoadingCategorias => _isLoadingCategorias;
  String? get errorMessage => _errorMessage;
  String? get successMessage => _successMessage;
  bool get loadingExistingPhoto => _loadingExistingPhoto;

  /// Tope de fotos por pedido. Lo dice el backend, no la app: subirlo no
  /// debería exigir publicar una versión nueva.
  int get maxFotos => _maxFotos;
  bool get puedeAgregarMasFotos => _fotos.length < _maxFotos;

  ClienteDireccionModel? get direccionSeleccionada => _direccionSeleccionada;
  List<ClienteDireccionModel> get direccionesGuardadas =>
      List.unmodifiable(_direccionesGuardadas);

  bool get hasLocation => _latitud != null && _longitud != null;

  /// Ubicación en el mapa y referencia son los dos obligatorios: la
  /// coordenada dice a qué cuadra ir y la referencia a qué puerta.
  bool get ubicacionRequisitoCumplido =>
      hasLocation && _referenciaEntrega.trim().length >= 10;

  bool get hasFoto => _fotos.isNotEmpty;
  bool get isEditMode => _solicitudEditar != null;
  bool get hasExistingPhoto => _fotosExistentesCargadas
      ? _fotosExistentes.isNotEmpty
      : (_solicitudEditar?.imagenesIds.isNotEmpty ?? false);

  /// El requisito de foto se cumple con una selección nueva o, en edición,
  /// con la foto existente -- evita forzar re-upload al editar otros campos.
  bool get fotoRequisitoCumplido => hasFoto || (isEditMode && hasExistingPhoto);

  List<CategoriaOption> get categoriasProducto =>
      _categorias.where((c) => c.esProducto).toList();

  List<CategoriaOption> get categoriasServicio =>
      _categorias.where((c) => c.esServicio).toList();

  /// Pool de categorías filtrado según el tipo de solicitud actual.
  /// El orden viene garantizado por el backend (columna `orden` ASC).
  List<CategoriaOption> get categoriasParaTipoActual =>
      switch (_tipoSolicitud) {
        TipoSolicitudEnum.producto => categoriasProducto,
        TipoSolicitudEnum.servicio => categoriasServicio,
        _ => _categorias.where((c) => c.esProducto || c.esServicio).toList(),
      };

  Set<int> get categoriasSeleccionadas =>
      Set.unmodifiable(_categoriasSeleccionadas);

  bool get hasCategoriasValidas => _categoriasSeleccionadas.isNotEmpty;

  List<int> get categoriaIdsSeleccionadas => _categoriasSeleccionadas.toList();

  bool get showCategoriaOtroInput => _categoriasSeleccionadas.any(
    (id) => _categorias.any(
      (c) => c.id == id && c.nombre.trim().toUpperCase() == 'OTRO',
    ),
  );

  String get categoriaOtro => _categoriaOtro;

  bool get isFormValid =>
      hasFoto &&
      ubicacionRequisitoCumplido &&
      hasCategoriasValidas &&
      (!showCategoriaOtroInput || _categoriaOtro.trim().isNotEmpty);

  Future<void> cargarCategorias() async {
    try {
      _isLoadingCategorias = true;
      _errorMessage = null;
      notifyListeners();

      _categorias = await _solicitudService.getActiveCategories();

      if (_solicitudEditar != null) {
        _preselectCategorias();
      } else {
        final validIds = _categorias.map((c) => c.id).toSet();
        _categoriasSeleccionadas.removeWhere((id) => !validIds.contains(id));
        if (_categoriaInicial != null && validIds.contains(_categoriaInicial)) {
          _categoriasSeleccionadas = {_categoriaInicial};
        }
      }

      _isLoadingCategorias = false;
      notifyListeners();
    } on SolicitudException catch (e) {
      _isLoadingCategorias = false;
      _errorMessage = e.message;
      notifyListeners();
    } catch (e) {
      _isLoadingCategorias = false;
      _errorMessage = AppErrorMessages.fromException(e);
      notifyListeners();
    }
  }

  /// Trae la foto ya guardada de la solicitud en edición. No bloquea el
  /// formulario si falla: sigue permitiendo guardar mientras exista `imagenId`.
  Future<void> cargarFotosExistentes() async {
    final ids = _solicitudEditar?.imagenesIds ?? const <String>[];
    if (ids.isEmpty) return;

    _loadingExistingPhoto = true;
    notifyListeners();
    try {
      final bytes = <Uint8List>[];
      for (final id in ids) {
        bytes.add(await _solicitudService.getRequestImageBytes(id));
      }
      _fotosExistentes = bytes;
      _fotosExistentesCargadas = true;
    } catch (_) {
      _fotosExistentes = [];
    } finally {
      _loadingExistingPhoto = false;
      notifyListeners();
    }
  }

  /// El tope lo gobierna el backend; si no responde se usa el del servidor
  /// por defecto, que es el mismo que trae la migración 084.
  Future<void> cargarLimiteFotos() async {
    final max = await AppConfigService().pedidoImagenesMax();
    if (max != null && max != _maxFotos) {
      _maxFotos = max;
      notifyListeners();
    }
  }

  void updateDescripcion(String value) {
    _descripcion = value;
    _errorMessage = null;
    notifyListeners();
  }

  void updateCantidad(int value) {
    _cantidad = value;
    _errorMessage = null;
    notifyListeners();
  }

  void updateTipoSolicitud(TipoSolicitudEnum value) {
    if (_tipoSolicitud != value) _categoriasSeleccionadas = {};
    _tipoSolicitud = value;
    _errorMessage = null;
    notifyListeners();
  }

  void toggleCategoria(int id) {
    if (_categoriasSeleccionadas.contains(id)) {
      _categoriasSeleccionadas.remove(id);
    } else {
      _categoriasSeleccionadas.add(id);
    }
    _errorMessage = null;
    notifyListeners();
  }

  /// Reemplaza todo el conjunto seleccionado (lo llama el bottom sheet al confirmar).
  void setCategoriasSeleccionadas(Set<int> nuevas) {
    _categoriasSeleccionadas = Set.of(nuevas);
    _errorMessage = null;
    notifyListeners();
  }

  void updateCategoriaOtro(String value) {
    _categoriaOtro = value;
    _errorMessage = null;
    notifyListeners();
  }

  void updateTexto(String value) {
    _descripcion = value;
    _errorMessage = null;
    notifyListeners();
  }

  void quitarFoto(int index) {
    if (index < 0 || index >= _fotos.length) return;
    _fotos.removeAt(index);
    notifyListeners();
  }

  /// Quita una foto ya guardada de la solicitud. A diferencia de [quitarFoto]
  /// (fotos recién elegidas sin subir), esta sí necesita ir a la API.
  void quitarFotoExistente(int index) {
    if (index < 0 || index >= _fotosExistentes.length) return;
    _fotosExistentes = List.of(_fotosExistentes)..removeAt(index);
    _fotosExistentesModificadas = true;
    notifyListeners();
  }

  /// Reordenar cambia cuál es la portada: la primera de la lista es la que
  /// se ve en las tarjetas y en el chat.
  void moverFoto(int desde, int hasta) {
    if (desde < 0 || desde >= _fotos.length) return;
    final destino = hasta > desde ? hasta - 1 : hasta;
    if (destino < 0 || destino >= _fotos.length) return;
    _fotos.insert(destino, _fotos.removeAt(desde));
    notifyListeners();
  }

  void limpiarFotos() {
    _fotos.clear();
    notifyListeners();
  }

  /// Elegir una dirección de la libreta precarga la ubicación del pedido: el
  /// caso común pasa a ser confirmar, no volver a ubicar el pin.
  void selectDireccion(ClienteDireccionModel? d) {
    _direccionSeleccionada = d;
    if (d != null && d.tieneUbicacion) {
      _latitud = d.latitud;
      _longitud = d.longitud;
      _referenciaEntrega = d.referencia;
      _callePrincipal = d.callePrincipal ?? '';
      _calleSecundaria = d.calleSecundaria ?? '';
      _numeroCasa = d.numeroCasa ?? '';
    }
    _errorMessage = null;
    notifyListeners();
  }

  /// Punto elegido en el mapa. Deja de coincidir con la dirección guardada,
  /// así que el pedido pasa a llevar su propia ubicación.
  void setUbicacion(double lat, double lon) {
    _latitud = lat;
    _longitud = lon;
    _errorMessage = null;
    notifyListeners();
  }

  void updateReferenciaEntrega(String value) {
    _referenciaEntrega = value;
    _errorMessage = null;
    notifyListeners();
  }

  void updateDetalleDireccion({
    String? callePrincipal,
    String? calleSecundaria,
    String? numeroCasa,
  }) {
    if (callePrincipal != null) _callePrincipal = callePrincipal;
    if (calleSecundaria != null) _calleSecundaria = calleSecundaria;
    if (numeroCasa != null) _numeroCasa = numeroCasa;
    notifyListeners();
  }

  void updateFechaExpiracion(DateTime? date) {
    _fechaExpiracion = date;
    notifyListeners();
  }

  /// Precarga la ubicación desde la dirección principal de la libreta, para
  /// que solo haya que confirmar. Falla en silencio si no hay libreta.
  Future<void> precargarDireccionPrincipal() async {
    try {
      _direccionesGuardadas = (await _clientAddressService.listAddresses())
          .where((d) => d.tieneUbicacion)
          .toList();
      if (isEditMode || hasLocation) {
        notifyListeners();
        return;
      }
      final principal = _direccionesGuardadas
          .where((d) => d.esPrincipal)
          .firstOrNull;
      final elegida = principal ?? _direccionesGuardadas.firstOrNull;
      if (elegida != null) {
        selectDireccion(elegida);
      } else {
        notifyListeners();
      }
    } catch (_) {
      // Sin libreta disponible el formulario sigue siendo usable.
    }
  }

  /// Texto legible del punto elegido, sin pintar el mapa. Sale del
  /// territorio que derivó el backend; si no resolvió, no se inventa nada.
  String get ubicacionLabel {
    final destino =
        _direccionSeleccionada ?? _solicitudEditar?.direccionEntrega;
    final partes = [
      destino?.parroquiaNombre ?? '',
      destino?.cantonNombre ?? '',
    ].where((p) => p.trim().isNotEmpty).toList();
    if (partes.isNotEmpty) return partes.join(', ');
    return hasLocation ? 'Ubicación marcada en el mapa' : '';
  }

  /// Guarda en la libreta el punto marcado, para no reabrir el mapa la
  /// próxima vez. La primera que guarda queda como principal.
  Future<bool> guardarUbicacionActual() async {
    if (!ubicacionRequisitoCumplido) return false;
    try {
      final creada = await _clientAddressService.createAddress(
        latitud: _latitud!,
        longitud: _longitud!,
        referencia: _referenciaEntrega.trim(),
        callePrincipal: _opcional(_callePrincipal),
        calleSecundaria: _opcional(_calleSecundaria),
        numeroCasa: _opcional(_numeroCasa),
        esPrincipal: _direccionesGuardadas.isEmpty,
      );
      _direccionesGuardadas = [..._direccionesGuardadas, creada];
      _direccionSeleccionada = creada;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Solo sirve para centrar el mapa la primera vez. Si el permiso está
  /// denegado no pasa nada: el pedido ya no depende del GPS para publicarse.
  Future<void> sugerirUbicacionDesdeGps() async {
    try {
      _isObtainingLocation = true;
      notifyListeners();

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      _gpsLat = position.latitude;
      _gpsLon = position.longitude;
    } catch (_) {
      _gpsLat = null;
      _gpsLon = null;
    } finally {
      _isObtainingLocation = false;
      notifyListeners();
    }
  }

  /// Con la cámara se agrega de a una; desde la galería el cliente puede
  /// marcar varias de una vez, que es el caso de una lista de compras.
  Future<void> seleccionarFotos({required bool usarCamara}) async {
    try {
      _errorMessage = null;
      final espacio = _maxFotos - _fotos.length;
      if (espacio <= 0) {
        _errorMessage = 'Ya agregaste el máximo de $_maxFotos fotos.';
        notifyListeners();
        return;
      }

      if (usarCamara) {
        final foto = await ImageCompressionService.pickOne(
          source: ImageSource.camera,
          preset: ImagePreset.catalogo,
        );
        if (foto != null) _fotos.add(foto);
      } else {
        final seleccion = await ImageCompressionService.pickMultiple(
          preset: ImagePreset.catalogo,
          maximo: espacio,
        );
        _fotos.addAll(seleccion.images);
        if (seleccion.omitidas > 0) {
          _errorMessage =
              'Solo puedes agregar $_maxFotos fotos, así que se tomaron las '
              'primeras ${seleccion.images.length}.';
        } else if (seleccion.fallidas > 0) {
          _errorMessage =
              'No pudimos procesar ${seleccion.fallidas} de las fotos que '
              'elegiste. Intenta con otras.';
        }
      }
      notifyListeners();
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      notifyListeners();
    }
  }

  /// Último intento rechazado por falta de negocios en el radio, guardado
  /// para poder reenviarlo si el cliente decide publicar igual.
  SolicitudCreateRequest? _pendienteSinCobertura;

  /// Lo mismo para la edición: mover el pin a una zona sin negocios frena el
  /// guardado igual que frena la publicación.
  SolicitudUpdateRequest? _pendienteEdicionSinCobertura;
  String? _avisoSinCobertura;

  String? get avisoSinCobertura => _avisoSinCobertura;

  void descartarAvisoSinCobertura() {
    _pendienteSinCobertura = null;
    _pendienteEdicionSinCobertura = null;
    _avisoSinCobertura = null;
    notifyListeners();
  }

  /// Reenvía el pedido que el backend frenó, ya con la confirmación explícita
  /// del cliente.
  Future<SolicitudResponse?> publicarSinCobertura() async {
    final pendiente = _pendienteSinCobertura;
    if (pendiente == null) return null;
    _pendienteSinCobertura = null;
    _avisoSinCobertura = null;
    return _enviarCreacion(pendiente.copyWith(confirmarSinCobertura: true));
  }

  /// Reenvía la edición que el backend frenó, ya confirmada por el cliente.
  Future<SolicitudResponse?> guardarSinCobertura() async {
    final pendiente = _pendienteEdicionSinCobertura;
    if (pendiente == null) return null;
    _pendienteEdicionSinCobertura = null;
    _avisoSinCobertura = null;
    return _enviarActualizacion(
      pendiente.copyWith(confirmarSinCobertura: true),
    );
  }

  Future<SolicitudResponse?> crearSolicitud() async {
    if (!isFormValid) {
      if (!hasFoto) {
        _errorMessage = 'Agrega una foto de producto que buscas';
      } else if (!hasLocation) {
        _errorMessage = 'Marca en el mapa dónde quieres recibir tu pedido';
      } else if (_referenciaEntrega.trim().length < 10) {
        _errorMessage = 'Describe el lugar donde quieres recibir tu pedido';
      } else if (!hasCategoriasValidas) {
        _errorMessage = 'Selecciona una categoría para tu pedido';
      } else if (showCategoriaOtroInput && _categoriaOtro.trim().isEmpty) {
        _errorMessage =
            'Especifica el producto o servicio que buscas en la categoría Otro';
      } else {
        _errorMessage = 'Completa tipo de pedido, categorías y título';
      }
      notifyListeners();
      return null;
    }

    // El título ya no lo arma el frontend -- lo calcula el backend a
    // partir de esta descripción, consistente en notificaciones incluidas.
    final descripcion = _descripcion.trim();

    return _enviarCreacion(
      SolicitudCreateRequest(
        descripcion: descripcion,
        fotosBase64: _fotos.map((f) => f.base64).toList(),
        latitud: _latitud!,
        longitud: _longitud!,
        referenciaEntrega: _referenciaEntrega.trim(),
        callePrincipal: _opcional(_callePrincipal),
        calleSecundaria: _opcional(_calleSecundaria),
        numeroCasa: _opcional(_numeroCasa),
        tipoSolicitud: showCategoriaOtroInput
            ? TipoSolicitudEnum.otro
            : _tipoSolicitud,
        categoriaIds: categoriaIdsSeleccionadas,
        categoriaOtro: showCategoriaOtroInput ? _categoriaOtro.trim() : null,
        fechaExpiracion: _fechaExpiracion?.toIso8601String().split('T').first,
        clienteDireccionId: _direccionSeleccionada?.id,
      ),
    );
  }

  Future<SolicitudResponse?> _enviarCreacion(
    SolicitudCreateRequest request,
  ) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final response = await _solicitudService.createRequest(request);

      _isLoading = false;
      _successMessage = 'Pedido creado exitosamente. ID: ${response.id}';
      notifyListeners();

      return response;
    } on SolicitudException catch (e) {
      _isLoading = false;
      if (e.codigo == kSinCoberturaEnRadio) {
        // No es un error del formulario: el pedido está bien armado, solo que
        // hoy no hay a quién mandárselo. Decide el cliente.
        _pendienteSinCobertura = request;
        _avisoSinCobertura = e.message;
      } else {
        _errorMessage = e.message;
      }
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  static String? _opcional(String value) {
    final limpio = value.trim();
    return limpio.isEmpty ? null : limpio;
  }

  /// Preselecciona las categorías a partir de los datos de la solicitud a editar.
  void _preselectCategorias() {
    if (_solicitudEditar == null) return;

    final backendIds = _solicitudEditar.categorias.map((c) => c.id).toSet();
    if (backendIds.isNotEmpty) {
      _categoriasSeleccionadas = backendIds;
      return;
    }

    final legacyId = _solicitudEditar.categoriaId;
    if (legacyId != null) _categoriasSeleccionadas = {legacyId};
  }

  Future<SolicitudResponse?> actualizarSolicitud() async {
    final tipoFinal = showCategoriaOtroInput
        ? TipoSolicitudEnum.otro
        : _tipoSolicitud;

    // null (no lo tocó) deja la descripción -- y el título derivado de
    // ella -- como estaban.
    final descripcionU = _opcional(_descripcion);

    return _enviarActualizacion(
      SolicitudUpdateRequest(
        descripcion: descripcionU,
        // null deja intactas las fotos que ya tiene; si el cliente quitó
        // alguna sin elegir otras, hay que mandar el resto en base64 igual.
        fotosBase64: _fotos.isNotEmpty
            ? _fotos.map((f) => f.base64).toList()
            : (_fotosExistentesModificadas
                  ? _fotosExistentes.map(base64Encode).toList()
                  : null),
        latitud: _latitud,
        longitud: _longitud,
        referenciaEntrega: _opcional(_referenciaEntrega),
        callePrincipal: _opcional(_callePrincipal),
        calleSecundaria: _opcional(_calleSecundaria),
        numeroCasa: _opcional(_numeroCasa),
        tipoSolicitud: tipoFinal,
        categoriaIds: categoriaIdsSeleccionadas.isNotEmpty
            ? categoriaIdsSeleccionadas
            : null,
        categoriaOtro: showCategoriaOtroInput ? _categoriaOtro.trim() : null,
        fechaExpiracion: _fechaExpiracion?.toIso8601String().split('T').first,
        clienteDireccionId: _direccionSeleccionada?.id,
      ),
    );
  }

  Future<SolicitudResponse?> _enviarActualizacion(
    SolicitudUpdateRequest request,
  ) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final updated = await _solicitudService.updateRequest(
        _solicitudEditar!.id,
        request,
      );
      _isLoading = false;
      notifyListeners();
      return updated;
    } on SolicitudException catch (e) {
      _isLoading = false;
      if (e.codigo == kSinCoberturaEnRadio) {
        // Igual que al crear: el formulario está bien, la ubicación nueva es
        // la que no alcanza a nadie. Decide el cliente.
        _pendienteEdicionSinCobertura = request;
        _avisoSinCobertura = e.message;
      } else {
        _errorMessage = e.message;
      }
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  void clearErrors() {
    _errorMessage = null;
    _successMessage = null;
    notifyListeners();
  }

  void resetForm() {
    _descripcion = '';
    _fotos.clear();
    _fotosExistentes = [];
    _latitud = null;
    _longitud = null;
    _referenciaEntrega = '';
    _callePrincipal = '';
    _calleSecundaria = '';
    _numeroCasa = '';
    _direccionSeleccionada = null;
    _fechaExpiracion = null;
    _tipoSolicitud = TipoSolicitudEnum.producto;
    _categoriasSeleccionadas = {};
    _categoriaOtro = '';
    _errorMessage = null;
    _successMessage = null;
    _pendienteSinCobertura = null;
    _pendienteEdicionSinCobertura = null;
    _avisoSinCobertura = null;
    notifyListeners();
  }
}
