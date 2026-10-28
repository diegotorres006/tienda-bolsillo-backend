import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/buscar_producto_controller.dart';
import 'package:tienda_bolsillo/controllers/mis_solicitudes_controller.dart'
    show SolicitudFilter;
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/utils/location_utils.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:tienda_bolsillo/widgets/category_picker_sheet.dart';
import 'package:tienda_bolsillo/widgets/delivery_location_sheet.dart';
import 'package:tienda_bolsillo/widgets/brand_camera_icon.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/product_description_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/screens/mis_pedidos_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const _verPedidosOpciones = [
  (SolicitudFilter.activas, 'Activos', LucideIcons.clock),
  (SolicitudFilter.cerradas, 'Completados', LucideIcons.checkCircle),
  (SolicitudFilter.canceladas, 'Cancelados', LucideIcons.xCircle),
];

class BuscarProductoScreen extends StatefulWidget {
  final SolicitudResponse? solicitudEditar;
  final bool isEmbedded;

  /// Preselecciona una categoría (ej. al entrar desde un acceso rápido del
  /// Home). Se ignora si ya se está editando una solicitud existente.
  final int? categoriaInicial;

  /// Permite que el Home preseleccione una categoría en el formulario ya
  /// existente cuando esta pantalla vive como tab persistente.
  final ValueListenable<int?>? categoriaSignal;

  const BuscarProductoScreen({
    super.key,
    this.solicitudEditar,
    this.isEmbedded = false,
    this.categoriaInicial,
    this.categoriaSignal,
  });

  @override
  State<BuscarProductoScreen> createState() => _BuscarProductoScreenState();
}

class _BuscarProductoScreenState extends State<BuscarProductoScreen> {
  late final BuscarProductoController _controller;
  final PageController _pageController = PageController();
  int _fotoActual = 0;
  final TextEditingController _textoController = TextEditingController();
  final TextEditingController _categoriaOtroController =
      TextEditingController();
  String? _errorLocal;
  // Guarda contra doble-submit mientras isLoading del controller aún no
  // se refleja en el botón (ej. dos taps rápidos esperando el GPS).
  bool _isPublicando = false;

  @override
  void initState() {
    super.initState();
    _controller = BuscarProductoController(
      solicitudService: SolicitudService(),
      solicitudEditar: widget.solicitudEditar,
      categoriaInicial: widget.categoriaInicial,
    );
    _textoController.text = _controller.descripcion;
    _categoriaOtroController.text = _controller.categoriaOtro;
    _controller.addListener(_onControllerChanged);
    widget.categoriaSignal?.addListener(_onCategoriaSignal);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.cargarCategorias();
      // El GPS solo sugiere dónde centrar el mapa; no fija la ubicación del
      // pedido, para no pisar la coordenada guardada en modo edición.
      _controller.sugerirUbicacionDesdeGps();
      _controller.precargarDireccionPrincipal();
      if (_controller.isEditMode) _controller.cargarFotosExistentes();
      _controller.cargarLimiteFotos();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    widget.categoriaSignal?.removeListener(_onCategoriaSignal);
    _pageController.dispose();
    _textoController.dispose();
    _categoriaOtroController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onCategoriaSignal() {
    final id = widget.categoriaSignal?.value;
    if (id != null) _controller.setCategoriasSeleccionadas({id});
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (_textoController.text != _controller.descripcion) {
      _textoController.text = _controller.descripcion;
    }
    if (_categoriaOtroController.text != _controller.categoriaOtro) {
      _categoriaOtroController.text = _controller.categoriaOtro;
    }
    setState(() {});
  }

  Future<void> _pickPhoto() async {
    final source = await showImageSourceSheet(context);
    if (source != null && mounted) {
      await _controller.seleccionarFotos(
        usarCamara: source == ImageSource.camera,
      );
      if (mounted) _irAUltimaFoto();
    }
  }

  void _irAUltimaFoto() {
    final total = _controller.fotos.length;
    if (total == 0 || !_pageController.hasClients) return;
    _pageController.jumpToPage(total - 1);
    setState(() => _fotoActual = total - 1);
  }

  Future<void> _pickUbicacion() async {
    final result = await DeliveryLocationSheet.show(
      context,
      initialLat: _controller.latitud,
      initialLng: _controller.longitud,
      initialReferencia: _controller.referenciaEntrega,
      initialCallePrincipal: _controller.callePrincipal,
      initialCalleSecundaria: _controller.calleSecundaria,
      initialNumeroCasa: _controller.numeroCasa,
      gpsLat: _controller.gpsLat,
      gpsLng: _controller.gpsLon,
      guardadas: _controller.direccionesGuardadas,
      etiquetaUbicacion: _controller.ubicacionLabel,
      origenActual: _controller.direccionSeleccionada,
    );
    if (result == null || !mounted) return;

    if (result.origen != null) {
      _controller.selectDireccion(result.origen);
    } else {
      _controller.setUbicacion(result.lat, result.lng);
    }
    _controller.updateReferenciaEntrega(result.referencia);
    _controller.updateDetalleDireccion(
      callePrincipal: result.callePrincipal ?? '',
      calleSecundaria: result.calleSecundaria ?? '',
      numeroCasa: result.numeroCasa ?? '',
    );

    if (result.guardarEnLibreta) {
      final guardada = await _controller.guardarUbicacionActual();
      if (!mounted) return;
      if (guardada) {
        AppTheme.showSuccessToast(context, 'Ubicación guardada');
      } else {
        AppTheme.showErrorToast(
          context,
          'No pudimos guardarla, pero tu pedido sigue listo',
        );
      }
    }
  }

  Future<void> _pickDescription() async {
    final result = await ProductDescriptionSheet.show(
      context,
      initialText: _controller.descripcion,
    );
    if (result != null && mounted) {
      _controller.updateTexto(result);
      _textoController.text = result;
    }
  }

  Future<void> _showCategorySheet(BuscarProductoController c) async {
    final result = await CategoryPickerSheet.showSingle(
      context,
      categorias: c.categoriasParaTipoActual,
      selectedIds: c.categoriasSeleccionadas,
      isLoading: c.isLoadingCategorias,
    );
    if (!mounted) return;
    c.setCategoriasSeleccionadas(result == null ? {} : {result});
  }

  Future<void> _handlePublicar() async {
    if (_isPublicando) return;
    _isPublicando = true;
    try {
      await _doHandlePublicar();
    } finally {
      _isPublicando = false;
    }
  }

  /// El backend frenó el pedido por falta de negocios en la categoría; no es
  /// un error del formulario, así que decide el cliente si continúa o no.
  Future<bool> _confirmarSinCobertura(String aviso, {required bool esEdicion}) {
    final verbo = esEdicion ? 'guardarlo' : 'publicarlo';
    return AppDialog.confirm(
      context,
      title: 'Sin negocios cerca',
      message:
          '$aviso\n\nPuedes mover la ubicación o $verbo igual: si algún '
          'negocio aparece más adelante, lo verá.',
      confirmLabel: esEdicion ? 'Guardar igual' : 'Publicar igual',
      cancelLabel: 'Cambiar ubicación',
    );
  }

  Future<void> _doHandlePublicar() async {
    FocusScope.of(context).unfocus();
    setState(() => _errorLocal = null);

    if (!_controller.fotoRequisitoCumplido) {
      setState(() => _errorLocal = 'Agrega una foto del producto que buscas');
      return;
    }
    if (!_controller.ubicacionRequisitoCumplido) {
      setState(
        () => _errorLocal = 'Marca la ubicación y agrega una referencia',
      );
      return;
    }
    if (!_controller.hasCategoriasValidas) {
      setState(() => _errorLocal = 'Selecciona una categoría para tu pedido');
      return;
    }
    if (_controller.showCategoriaOtroInput &&
        _controller.categoriaOtro.trim().isEmpty) {
      setState(() => _errorLocal = 'Especifica el tipo en la categoría Otra');
      return;
    }
    if (!isWithinCuencaCoverage(_controller.latitud!, _controller.longitud!)) {
      await AppDialog.zonaNoDisponible(context);
      return;
    }

    if (_controller.isEditMode) {
      var response = await _controller.actualizarSolicitud();
      if (!mounted) return;

      final avisoEdicion = _controller.avisoSinCobertura;
      if (response == null && avisoEdicion != null) {
        final guardarIgual = await _confirmarSinCobertura(
          avisoEdicion,
          esEdicion: true,
        );
        if (!mounted) return;
        if (!guardarIgual) {
          _controller.descartarAvisoSinCobertura();
          await _pickUbicacion();
          return;
        }
        response = await _controller.guardarSinCobertura();
        if (!mounted) return;
      }

      if (response != null) {
        AppDialog.success(
          context,
          title: 'Actualizado',
          message: 'Pedido actualizado exitosamente',
        );
        Navigator.pop(context, true);
        return;
      }
      if (_controller.errorMessage != null) {
        setState(() => _errorLocal = _controller.errorMessage);
      }
      return;
    }

    var response = await _controller.crearSolicitud();
    if (!mounted) return;

    final aviso = _controller.avisoSinCobertura;
    if (response == null && aviso != null) {
      final publicarIgual = await _confirmarSinCobertura(
        aviso,
        esEdicion: false,
      );
      if (!mounted) return;
      if (!publicarIgual) {
        _controller.descartarAvisoSinCobertura();
        await _pickUbicacion();
        return;
      }
      response = await _controller.publicarSinCobertura();
      if (!mounted) return;
    }

    if (response != null) {
      _controller.resetForm();
      _textoController.clear();
      _categoriaOtroController.clear();
      setState(() => _errorLocal = null);
      AppTheme.showSuccessToast(
        context,
        'Pedido publicado. Los negocios ya pueden verte.',
        duration: const Duration(seconds: 3),
      );
      return;
    }
    if (_controller.errorMessage != null) {
      setState(() => _errorLocal = _controller.errorMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _controller,
      child: AppScaffold(
        title: widget.isEmbedded ? 'Pide' : 'Pídelo',

        safeArea: false,

        actions: widget.isEmbedded
            ? [
                AppFilterButton(
                  groups: [
                    AppFilterGroup(
                      title: 'Ver Pedidos',
                      options: [
                        for (final (filtro, label, icon) in _verPedidosOpciones)
                          AppFilterOption(
                            label: label,
                            icon: icon,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    MisPedidosScreen(estadoFiltro: filtro),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ]
            : null,
        body: Consumer<BuscarProductoController>(
          builder: (context, c, _) {
            final errorMsg =
                _errorLocal ??
                (c.errorMessage != null && !c.isLoading
                    ? c.errorMessage
                    : null);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (errorMsg != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.scale(context, AppTheme.spacing16),
                      0,
                      AppTheme.scale(context, AppTheme.spacing16),
                      AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    child: _buildErrorBanner(errorMsg),
                  ),

                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildPhotoCard(c),

                      if (c.showCategoriaOtroInput)
                        Positioned(
                          top: AppTheme.scale(context, AppTheme.spacing12),
                          left: AppTheme.scale(context, AppTheme.spacing12),
                          right: AppTheme.scale(context, AppTheme.spacing12),
                          child: _buildCategoriaOtroField(c),
                        ),
                      if (_hasVisiblePhoto(c))
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _buildActionIconsBar(c),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Hay algo que mostrar en el visor: una foto recién elegida, o —en modo
  /// edición— la foto que ya tiene la solicitud.
  bool _hasVisiblePhoto(BuscarProductoController c) =>
      c.fotos.isNotEmpty || (c.isEditMode && c.fotosExistentes.isNotEmpty);

  /// Lo que se ve en el pager: las fotos recién elegidas reemplazan por
  /// completo a las guardadas en cuanto el cliente elige una nueva.
  List<ImageProvider> _imagenesVisibles(BuscarProductoController c) {
    if (c.fotos.isNotEmpty) {
      return c.fotos.map((f) => MemoryImage(f.bytes) as ImageProvider).toList();
    }
    return c.fotosExistentes
        .map((b) => MemoryImage(b) as ImageProvider)
        .toList();
  }

  Widget _buildPhotoCard(BuscarProductoController c) {
    final imagenes = _imagenesVisibles(c);
    if (imagenes.isNotEmpty) {
      return ClipRect(
        child: _buildFilledPhoto(
          imagenes,
          c: c,
          // Solo aplica a fotos recién elegidas: las guardadas no se pueden
          // reordenar sin reemplazarlas todas.
          puedeCambiarPortada: c.fotos.isNotEmpty,
        ),
      );
    }
    if (c.isEditMode && c.loadingExistingPhoto) {
      return ClipRect(child: _buildLoadingPhoto());
    }
    return ClipRect(child: _buildEmptyPhoto());
  }

  // Píldora flotante sobre la foto, mismo patrón que "Arma tu Pedido"
  // (crear_oferta_screen.dart) -- mantener ambos en sync si cambia el diseño.
  Widget _buildActionIconsBar(BuscarProductoController c) {
    final hasDesc = c.descripcion.trim().isNotEmpty;
    final hasUbicacion = c.ubicacionRequisitoCumplido;
    final canSend =
        c.fotoRequisitoCumplido &&
        hasUbicacion &&
        c.hasCategoriasValidas &&
        !c.isLoading &&
        !_isPublicando;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [AppTheme.overlayStrong, Colors.transparent],
          stops: [0.0, 1.0],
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
          child: Center(
            child: _buildRequisitosPill(
              c: c,
              hasDesc: hasDesc,
              hasUbicacion: hasUbicacion,
              canSend: canSend,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRequisitosPill({
    required BuscarProductoController c,
    required bool hasDesc,
    required bool hasUbicacion,
    required bool canSend,
  }) {
    return IgIconsPill(
      // Agrupación propia: un solo divisor antes de "Enviar" (no uno
      // entre cada requisito), así que maneja su propio espaciado.
      showSeparators: false,
      children: [
        // Categoría — etiqueta/tag, obligatoria
        _buildRequisitoIcon(
          icon: c.hasCategoriasValidas ? LucideIcons.tag : LucideIcons.tag,
          label: 'Categoría',
          completado: c.hasCategoriasValidas,
          onTap: () => _showCategorySheet(c),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        // Descripción — globo de comentario, opcional
        _buildRequisitoIcon(
          icon: hasDesc ? LucideIcons.messageCircle : LucideIcons.messageCircle,
          label: 'Detalle',
          completado: hasDesc,
          onTap: _pickDescription,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        // Ubicación — punto en el mapa + referencia, obligatoria
        _buildRequisitoIcon(
          icon: LucideIcons.mapPin,
          label: 'Ubicación',
          completado: hasUbicacion,
          onTap: _pickUbicacion,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        Container(
          width: 1,
          height: AppTheme.scale(context, AppTheme.icon20),
          color: AppTheme.primaryColor.withValues(alpha: 0.35),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
        _buildEnviarIcon(c: c, canSend: canSend),
      ],
    );
  }

  /// Mismo lenguaje visual que los requisitos, pero solo se habilita cuando
  /// la categoría (único campo obligatorio) está completa.
  Widget _buildEnviarIcon({
    required BuscarProductoController c,
    required bool canSend,
  }) {
    if (_isPublicando) {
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
      label: c.isEditMode ? 'Guardar' : 'Enviar',
      color: AppTheme.primaryColor,
      size: AppTheme.scale(context, AppTheme.icon20),
      onTap: canSend ? _handlePublicar : null,
    );
  }

  /// Ícono de requisito con un check superpuesto en cuanto se completa el
  /// campo correspondiente (categoría/descripción/dirección).
  Widget _buildRequisitoIcon({
    required IconData icon,
    required String label,
    required bool completado,
    required VoidCallback onTap,
  }) {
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

  Widget _buildEmptyPhoto() {
    // Sin `label`: solo declara que es un botón; el texto interno ya se lee.
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: _pickPhoto,
        child: Container(
          color: AppTheme.textPrimary,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: AppTheme.scale(context, AppTheme.photoPickerCircle),
                height: AppTheme.scale(context, AppTheme.photoPickerCircle),
                decoration: const BoxDecoration(
                  color: AppTheme.onDarkFaint,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: BrandCameraIcon(size: AppTheme.icon36),
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              Text(
                'Agrega fotos de los productos que buscas',
                textAlign: TextAlign.center,
                style: AppTheme.titleSmall.copyWith(color: AppTheme.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilledPhoto(
    List<ImageProvider> imagenes, {
    required BuscarProductoController c,
    required bool puedeCambiarPortada,
  }) {
    final indice = _fotoActual.clamp(0, imagenes.length - 1);
    final esPortada = indice == 0;

    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: 'Fotos del producto que buscas',
          child: PageView.builder(
            controller: _pageController,
            itemCount: imagenes.length,
            onPageChanged: (i) => setState(() => _fotoActual = i),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => AppImageViewer.show(context, imagenes[i]),
              child: BlurredCoverImage(image: imagenes[i]),
            ),
          ),
        ),

        // Más separación que el default para no quedar debajo de la barra
        // de acciones que flota abajo.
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
                if (c.puedeAgregarMasFotos)
                  IgIconButton(
                    icon: LucideIcons.plus,
                    label: 'Agregar',
                    color: AppTheme.black,
                    size: AppTheme.scale(context, AppTheme.icon20),
                    onTap: _pickPhoto,
                  ),
                if (puedeCambiarPortada && imagenes.length > 1 && !esPortada)
                  IgIconButton(
                    icon: LucideIcons.star,
                    label: 'Portada',
                    color: AppTheme.black,
                    size: AppTheme.scale(context, AppTheme.icon20),
                    onTap: () => _hacerPortada(c, indice),
                  ),
                IgIconButton(
                  icon: LucideIcons.x,
                  label: 'Quitar',
                  color: AppTheme.black,
                  size: AppTheme.scale(context, AppTheme.icon20),
                  onTap: () => _quitarFoto(c, indice),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// La portada es la que se ve en las tarjetas y en el chat, así que el
  /// cliente tiene que poder elegirla sin rehacer la selección entera.
  void _hacerPortada(BuscarProductoController c, int indice) {
    c.moverFoto(indice, 0);
    if (_pageController.hasClients) _pageController.jumpToPage(0);
    setState(() => _fotoActual = 0);
  }

  void _quitarFoto(BuscarProductoController c, int indice) {
    // Debe quitar de la misma lista que muestra `_imagenesVisibles`.
    final usandoNuevas = c.fotos.isNotEmpty;
    if (usandoNuevas) {
      c.quitarFoto(indice);
    } else {
      c.quitarFotoExistente(indice);
    }
    final total = usandoNuevas ? c.fotos.length : c.fotosExistentes.length;
    final destino = indice >= total ? total - 1 : indice;
    if (destino >= 0 && _pageController.hasClients) {
      _pageController.jumpToPage(destino);
    }
    setState(() => _fotoActual = destino < 0 ? 0 : destino);
  }

  Widget _buildLoadingPhoto() {
    return Container(
      color: AppTheme.textPrimary,
      child: const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      ),
    );
  }

  Widget _buildCategoriaOtroField(BuscarProductoController c) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing14),
        vertical: AppTheme.scale(context, AppTheme.spacing4),
      ),
      decoration: BoxDecoration(
        color: AppTheme.overlayStrong,
        borderRadius: BorderRadius.circular(AppTheme.radius10),
      ),
      child: TextField(
        controller: _categoriaOtroController,
        onChanged: c.updateCategoriaOtro,
        maxLength: 100,
        textCapitalization: TextCapitalization.sentences,
        enabled: !c.isLoading,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 14),
          color: Colors.white,
        ),
        decoration: const InputDecoration(
          hintText: 'Especifica el tipo (ej: Mesón de cocina en cuarzo)',
          hintStyle: TextStyle(color: AppTheme.white),
          border: InputBorder.none,
          counterText: '',
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.errorColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.circleAlert,
            color: AppTheme.errorColor,
            size: AppTheme.icon18,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          Expanded(
            child: Text(
              message,
              textAlign: TextAlign.justify,
              style: AppTheme.errorLabel,
            ),
          ),
          // Área de toque mínima de 48dp y tooltip para el lector de pantalla.
          IconButton(
            onPressed: () => setState(() => _errorLocal = null),
            tooltip: 'Descartar aviso',
            iconSize: AppTheme.icon16,
            constraints: BoxConstraints(
              minWidth: AppTheme.scale(context, AppTheme.minTouchTarget),
              minHeight: AppTheme.scale(context, AppTheme.minTouchTarget),
            ),
            icon: const Icon(LucideIcons.x, color: AppTheme.errorColor),
          ),
        ],
      ),
    );
  }
}
