import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';
import 'package:tienda_bolsillo/service/client_address_service.dart';
import 'package:tienda_bolsillo/utils/referencia_entrega.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/location_picker/location_picker_screen.dart';
import 'package:tienda_bolsillo/widgets/location_picker/location_preview_map.dart';

class DeliveryLocation {
  final double lat;
  final double lng;
  final String referencia;
  final String? callePrincipal;
  final String? calleSecundaria;
  final String? numeroCasa;
  final bool guardarEnLibreta;
  final ClienteDireccionModel? origen;

  const DeliveryLocation({
    required this.lat,
    required this.lng,
    required this.referencia,
    this.callePrincipal,
    this.calleSecundaria,
    this.numeroCasa,
    this.guardarEnLibreta = false,
    this.origen,
  });
}

/// Dónde entregar el pedido: punto en el mapa y referencia, ambos
/// obligatorios, más calle y número como detalle opcional.
///
/// La ubicación no se toma del GPS: el cliente puede estar en una ciudad y
/// querer recibir el pedido en otra, y de esa coordenada dependen la
/// distancia, el costo de envío y qué negocios se enteran del pedido.
class DeliveryLocationSheet extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;
  final String? initialReferencia;
  final String? initialCallePrincipal;
  final String? initialCalleSecundaria;
  final String? initialNumeroCasa;

  /// Posición sugerida para centrar el mapa cuando todavía no hay coordenada.
  final double? gpsLat;
  final double? gpsLng;

  final List<ClienteDireccionModel> guardadas;
  final String etiquetaUbicacion;

  /// Dirección de la libreta con la que se abrió la hoja, para no ofrecerla
  /// como alternativa de sí misma.
  final ClienteDireccionModel? origenActual;

  const DeliveryLocationSheet({
    super.key,
    this.initialLat,
    this.initialLng,
    this.initialReferencia,
    this.initialCallePrincipal,
    this.initialCalleSecundaria,
    this.initialNumeroCasa,
    this.gpsLat,
    this.gpsLng,
    this.guardadas = const [],
    this.etiquetaUbicacion = '',
    this.origenActual,
  });

  static Future<DeliveryLocation?> show(
    BuildContext context, {
    double? initialLat,
    double? initialLng,
    String? initialReferencia,
    String? initialCallePrincipal,
    String? initialCalleSecundaria,
    String? initialNumeroCasa,
    double? gpsLat,
    double? gpsLng,
    List<ClienteDireccionModel> guardadas = const [],
    String etiquetaUbicacion = '',
    ClienteDireccionModel? origenActual,
  }) {
    return showModalBottomSheet<DeliveryLocation?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (_) => DeliveryLocationSheet(
        initialLat: initialLat,
        initialLng: initialLng,
        initialReferencia: initialReferencia,
        initialCallePrincipal: initialCallePrincipal,
        initialCalleSecundaria: initialCalleSecundaria,
        initialNumeroCasa: initialNumeroCasa,
        gpsLat: gpsLat,
        gpsLng: gpsLng,
        guardadas: guardadas,
        etiquetaUbicacion: etiquetaUbicacion,
        origenActual: origenActual,
      ),
    );
  }

  @override
  State<DeliveryLocationSheet> createState() => _DeliveryLocationSheetState();
}

class _DeliveryLocationSheetState extends State<DeliveryLocationSheet> {
  final _sheetController = DraggableScrollableController();
  final _addressService = ClientAddressService();
  late final TextEditingController _referenciaCtrl;
  late final TextEditingController _callePrincipalCtrl;
  late final TextEditingController _calleSecundariaCtrl;
  late final TextEditingController _numeroCasaCtrl;

  double? _lat;
  double? _lng;
  bool _mostrarDetalle = false;

  // El mapa solo se pinta si el cliente lo pide: entrar a corregir la
  // referencia no debería costar una descarga de tiles.
  bool _mostrarMapa = false;
  String _etiqueta = '';
  bool _puntoNuevo = false;
  bool _guardarEnLibreta = false;
  ClienteDireccionModel? _origen;

  // Arranca con el snapshot que trajo la pantalla que abrió esta hoja
  // (puede llegar vacío si esa pantalla todavía no terminaba de cargar la
  // libreta) y se reemplaza por la lista real apenas responde el backend,
  // para no mostrar direcciones obsoletas ni depender de un timing ajeno.
  late List<ClienteDireccionModel> _guardadas;
  bool _confirmando = false;

  // "Cambiar"/"Agregar nueva" empujan una pantalla completa con
  // `Navigator.push`; sin esta guardia, un doble-tap antes de que la
  // navegación complete abre dos mapas apilados.
  bool _navegandoAlMapa = false;

  @override
  void initState() {
    super.initState();
    _lat = widget.initialLat;
    _lng = widget.initialLng;
    _etiqueta = widget.etiquetaUbicacion;
    _origen = widget.origenActual;
    _puntoNuevo = widget.initialLat == null;
    _guardadas = List.of(widget.guardadas);
    _refreshGuardadas();
    _referenciaCtrl = TextEditingController(
      text: widget.initialReferencia ?? '',
    );
    _callePrincipalCtrl = TextEditingController(
      text: widget.initialCallePrincipal ?? '',
    );
    _calleSecundariaCtrl = TextEditingController(
      text: widget.initialCalleSecundaria ?? '',
    );
    _numeroCasaCtrl = TextEditingController(
      text: widget.initialNumeroCasa ?? '',
    );
    _mostrarDetalle = [
      _callePrincipalCtrl.text,
      _calleSecundariaCtrl.text,
      _numeroCasaCtrl.text,
    ].any((t) => t.trim().isNotEmpty);
  }

  @override
  void dispose() {
    _sheetController.dispose();
    _referenciaCtrl.dispose();
    _callePrincipalCtrl.dispose();
    _calleSecundariaCtrl.dispose();
    _numeroCasaCtrl.dispose();
    super.dispose();
  }

  bool get _tieneUbicacion => _lat != null && _lng != null;

  bool get _direccionBloqueada => _origen?.isLocked ?? false;

  String? get _errorReferencia =>
      validarReferenciaEntrega(_referenciaCtrl.text);

  bool get _puedeConfirmar => _tieneUbicacion && _errorReferencia == null;

  Future<void> _abrirMapa() async {
    if (_navegandoAlMapa) return;
    _navegandoAlMapa = true;
    try {
      final result = await LocationPickerScreen.show(
        context,
        initialLat: _lat ?? widget.gpsLat,
        initialLng: _lng ?? widget.gpsLng,
      );
      if (result != null && mounted) {
        setState(() {
          _lat = result.lat;
          _lng = result.lng;
          _puntoNuevo = true;
          _origen = null;
          _etiqueta = '';
          _mostrarMapa = true;
        });
      }
    } finally {
      _navegandoAlMapa = false;
    }
  }

  /// A diferencia de `_abrirMapa` (que mueve el pin conservando lo que ya
  /// había escrito, para el caso "sigo ajustando el mismo punto suelto"),
  /// esto arranca una dirección desde cero: si no se limpiaba la referencia
  /// y las calles, quedaban con el texto de la dirección que estaba activa
  /// antes y, al no tocarlas, el guardado creaba un duplicado con el mismo
  /// texto pero coordenadas distintas.
  Future<void> _agregarNuevaUbicacion() async {
    if (_navegandoAlMapa) return;
    _navegandoAlMapa = true;
    try {
      final result = await LocationPickerScreen.show(
        context,
        initialLat: _lat ?? widget.gpsLat,
        initialLng: _lng ?? widget.gpsLng,
      );
      if (result == null || !mounted) return;
      setState(() {
        _lat = result.lat;
        _lng = result.lng;
        _puntoNuevo = true;
        _origen = null;
        _etiqueta = '';
        _mostrarMapa = true;
        _guardarEnLibreta = true;
        _referenciaCtrl.clear();
        _callePrincipalCtrl.clear();
        _calleSecundariaCtrl.clear();
        _numeroCasaCtrl.clear();
        _mostrarDetalle = false;
      });
    } finally {
      _navegandoAlMapa = false;
    }
  }

  /// "Cambiar" sobre una dirección de la libreta edita esa dirección (mueve
  /// su pin y la actualiza en el backend); sobre un punto suelto, se limita a
  /// mover el pin local. Antes ambos casos pasaban por `_abrirMapa`, que
  /// siempre trata el resultado como un punto nuevo — si el usuario después
  /// guardaba, terminaba creando una dirección duplicada en vez de corregir
  /// la que ya tenía seleccionada.
  Future<void> _cambiarUbicacion() async {
    final origen = _origen;
    if (origen == null) {
      await _abrirMapa();
      return;
    }
    if (origen.isLocked) {
      AppDialog.blocked(
        context,
        title: 'No se puede editar',
        message:
            'Esta ubicación está vinculada a un pedido activo, así que no se puede mover su pin.',
      );
      return;
    }
    if (_navegandoAlMapa) return;
    _navegandoAlMapa = true;
    try {
      final result = await LocationPickerScreen.show(
        context,
        initialLat: origen.latitud ?? _lat,
        initialLng: origen.longitud ?? _lng,
      );
      if (result == null || !mounted) return;
      final actualizada = await _addressService.updateAddress(
        origen.id,
        latitud: result.lat,
        longitud: result.lng,
      );
      if (!mounted) return;
      setState(() {
        _lat = actualizada.latitud;
        _lng = actualizada.longitud;
        _origen = actualizada;
        _etiqueta = [
          actualizada.parroquiaNombre,
          actualizada.cantonNombre,
        ].where((p) => p.trim().isNotEmpty).join(', ');
        _mostrarMapa = true;
        _guardadas = _guardadas
            .map((d) => d.id == actualizada.id ? actualizada : d)
            .toList();
      });
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error al actualizar',
        message: AppErrorMessages.fromException(e),
      );
    } finally {
      _navegandoAlMapa = false;
    }
  }

  Future<void> _refreshGuardadas() async {
    try {
      final fresh = await _addressService.listAddresses();
      if (!mounted) return;
      setState(
        () => _guardadas = fresh.where((d) => d.tieneUbicacion).toList(),
      );
    } catch (_) {
      // Se queda con el snapshot que ya tenía; no hay forma de refrescar.
    }
  }

  void _usarGuardada(ClienteDireccionModel d) {
    setState(() {
      _lat = d.latitud;
      _lng = d.longitud;
      _origen = d;
      _puntoNuevo = false;
      _guardarEnLibreta = false;
      _mostrarMapa = false;
      _etiqueta = [
        d.parroquiaNombre,
        d.cantonNombre,
      ].where((p) => p.trim().isNotEmpty).join(', ');
      _referenciaCtrl.text = d.referencia;
      _callePrincipalCtrl.text = d.callePrincipal ?? '';
      _calleSecundariaCtrl.text = d.calleSecundaria ?? '';
      _numeroCasaCtrl.text = d.numeroCasa ?? '';
    });
  }

  /// Editar la Referencia/Calle/Número de una dirección de la libreta acá
  /// solo cambiaba el texto local del pedido: nunca se mandaba al backend,
  /// así que al reabrir el selector la dirección guardada seguía con el
  /// texto viejo. Antes de confirmar, si el origen no está bloqueado y algo
  /// cambió, se sincroniza con un `PUT` para que quede guardado de verdad.
  Future<void> _persistirDetalleSiCambio() async {
    final origen = _origen;
    if (origen == null || origen.isLocked) return;

    final referencia = _referenciaCtrl.text.trim();
    final callePrincipal = _opcional(_callePrincipalCtrl.text);
    final calleSecundaria = _opcional(_calleSecundariaCtrl.text);
    final numeroCasa = _opcional(_numeroCasaCtrl.text);
    final cambio =
        referencia != origen.referencia ||
        callePrincipal != origen.callePrincipal ||
        calleSecundaria != origen.calleSecundaria ||
        numeroCasa != origen.numeroCasa;
    if (!cambio) return;

    try {
      final actualizada = await _addressService.updateAddress(
        origen.id,
        referencia: referencia,
        callePrincipal: callePrincipal ?? '',
        calleSecundaria: calleSecundaria ?? '',
        numeroCasa: numeroCasa ?? '',
      );
      _origen = actualizada;
    } catch (_) {
      // No se pudo sincronizar con la libreta; el pedido igual continúa con
      // el texto que el usuario escribió acá.
    }
  }

  Future<void> _confirmar() async {
    if (_confirmando) return;
    setState(() => _confirmando = true);
    await _persistirDetalleSiCambio();
    if (!mounted) return;
    Navigator.of(context).pop(
      DeliveryLocation(
        lat: _lat!,
        lng: _lng!,
        referencia: _referenciaCtrl.text.trim(),
        callePrincipal: _opcional(_callePrincipalCtrl.text),
        calleSecundaria: _opcional(_calleSecundariaCtrl.text),
        numeroCasa: _opcional(_numeroCasaCtrl.text),
        guardarEnLibreta: _puntoNuevo && _guardarEnLibreta,
        origen: _origen,
      ),
    );
  }

  static String? _opcional(String value) {
    final limpio = value.trim();
    return limpio.isEmpty ? null : limpio;
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      controller: _sheetController,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      snap: true,
      snapSizes: const [0.72, 0.95],
      builder: (context, scrollController) {
        return Column(
          children: [
            const SheetDragHandle(),
            _buildHeader(),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, 32),
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildGuardadasSection(),
                    _buildMapaSection(),
                    _buildGuardarCheck(),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing16),
                    ),
                    const Divider(height: 1),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing16),
                    ),
                    _buildReferenciaSection(),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing16),
                    ),
                    _buildDetalleSection(),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing20),
                    ),
                    CustomButton(
                      text: 'Confirmar',
                      onPressed: _puedeConfirmar ? _confirmar : null,
                      isDisabled: !_puedeConfirmar || _confirmando,
                      isLoading: _confirmando,
                      customColor: AppTheme.primaryColor,
                      height: AppTheme.scale(
                        context,
                        AppTheme.buttonHeightLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing4),
        AppTheme.scale(context, AppTheme.spacing8),
        AppTheme.scale(context, AppTheme.spacing8),
      ),
      child: SizedBox(
        height: AppTheme.scale(context, 40),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, 44),
              ),
              child: Text(
                'Ubicación de entrega',
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 16),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Positioned(
              right: 0,
              child: IconButton(
                icon: const Icon(LucideIcons.x, size: AppTheme.icon20),
                onPressed: () => Navigator.of(context).pop(null),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGuardadasSection() {
    if (_guardadas.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Tus ubicaciones',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        for (final d in _guardadas)
          Padding(
            padding: EdgeInsets.only(
              bottom: AppTheme.scale(context, AppTheme.spacing8),
            ),
            child: _buildGuardadaChip(d, seleccionada: d.id == _origen?.id),
          ),
        _buildAgregarNuevaChip(),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      ],
    );
  }

  /// Chip propio para crear, separado de los de la libreta: compartir el
  /// mismo control que "Cambiar" (editar la seleccionada) hacía fácil tocar
  /// uno pensando que era el otro y terminar creando un duplicado.
  Widget _buildAgregarNuevaChip() {
    return InkWell(
      onTap: _agregarNuevaUbicacion,
      borderRadius: BorderRadius.circular(AppTheme.radius10),
      child: Container(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          border: Border.all(color: AppTheme.primaryColor),
        ),
        child: Row(
          children: [
            const Icon(
              LucideIcons.plus,
              size: AppTheme.icon18,
              color: AppTheme.primaryColor,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
            Text(
              'Agregar nueva ubicación',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 14),
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGuardadaChip(
    ClienteDireccionModel d, {
    required bool seleccionada,
  }) {
    return InkWell(
      onTap: () => _usarGuardada(d),
      borderRadius: BorderRadius.circular(AppTheme.radius10),
      child: Container(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
        decoration: BoxDecoration(
          color: seleccionada
              ? AppTheme.primaryColor.withValues(alpha: 0.06)
              : null,
          borderRadius: BorderRadius.circular(AppTheme.radius10),
          border: Border.all(
            color: seleccionada ? AppTheme.primaryColor : AppTheme.border,
            width: seleccionada ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              LucideIcons.mapPin,
              size: AppTheme.icon18,
              color: seleccionada
                  ? AppTheme.primaryColor
                  : AppTheme.textSecondary,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
            Expanded(
              child: Text(
                d.descripcionCorta,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  fontWeight: seleccionada
                      ? FontWeight.w700
                      : FontWeight.normal,
                  color: seleccionada
                      ? AppTheme.primaryColor
                      : AppTheme.textPrimary,
                ),
              ),
            ),
            if (d.esPrincipal) ...[
              Text('Principal', style: AppTheme.caption),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
            ],
            if (seleccionada)
              const Icon(
                LucideIcons.checkCircle,
                size: AppTheme.icon18,
                color: AppTheme.primaryColor,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapaSection() {
    if (!_tieneUbicacion) {
      return CustomButton(
        text: 'Marcar en el mapa',
        onPressed: _abrirMapa,
        customColor: AppTheme.primaryColor,
        height: AppTheme.scale(context, AppTheme.buttonHeightLarge),
      );
    }

    // Cuando el punto viene de la libreta, el chip resaltado ya muestra cuál
    // está en uso (check + borde rojo); repetir esa info acá era redundante.
    // Sin chip que resaltar (punto suelto marcado a mano) sí hace falta
    // mostrar algo, así que ahí se mantiene el resumen o el mapa.
    final mostrarPreview = _mostrarMapa || _origen == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mostrarPreview) ...[
          if (_mostrarMapa)
            LocationPreviewMap(lat: _lat!, lng: _lng!)
          else
            _buildResumenUbicacion(),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton.icon(
              onPressed: _cambiarUbicacion,
              icon: const Icon(LucideIcons.mapPinned, size: AppTheme.icon16),
              label: const Text('Cambiar'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primaryColor,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Confirmación en texto, sin descargar tiles. Usa el territorio que el
  /// backend derivó de la coordenada.
  Widget _buildResumenUbicacion() {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.mapPin,
            size: AppTheme.icon20,
            color: AppTheme.successColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
          Expanded(
            child: Text(
              _etiqueta.isNotEmpty ? _etiqueta : 'Ubicación marcada',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 14),
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuardarCheck() {
    if (!_puntoNuevo || !_tieneUbicacion) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: AppTheme.scale(context, AppTheme.spacing4)),
      child: CheckboxListTile(
        value: _guardarEnLibreta,
        onChanged: (v) => setState(() => _guardarEnLibreta = v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        dense: true,
        // El checkbox y su separación se llevan ~60px del ancho; recortar la
        // separación es lo que permite que la etiqueta entre en una fila sin
        // achicar la letra todavía más.
        horizontalTitleGap: AppTheme.scale(context, AppTheme.spacing4),
        activeColor: AppTheme.primaryColor,
        title: Text(
          'Guardar esta ubicación para próximos pedidos',
          style: TextStyle(fontSize: AppTheme.scaleText(context, 11)),
        ),
      ),
    );
  }

  /// Envuelta en `AnimatedSize` y oculta hasta que hay una ubicación
  /// confirmada: antes de eso no tiene sentido pedir la referencia de un
  /// punto que todavía no existe, y al aparecer recién después de marcar el
  /// pin queda claro que son dos pasos distintos, no un solo formulario.
  Widget _buildReferenciaSection() {
    final error = _referenciaCtrl.text.isEmpty ? null : _errorReferencia;
    final bloqueada = _direccionBloqueada;
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: !_tieneUbicacion
          ? const SizedBox.shrink()
          : Container(
              padding: EdgeInsets.all(
                AppTheme.scale(context, AppTheme.spacing12),
              ),
              decoration: BoxDecoration(
                color: AppTheme.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppTheme.radius10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Referencia',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 14),
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: bloqueada
                          ? AppTheme.surfaceSubtle
                          : AppTheme.white,
                      borderRadius: BorderRadius.circular(AppTheme.radius10),
                      border: Border.all(
                        color: error != null
                            ? AppTheme.errorColor
                            : AppTheme.border,
                      ),
                    ),
                    child: TextField(
                      controller: _referenciaCtrl,
                      enabled: !bloqueada,
                      minLines: 3,
                      maxLines: null,
                      maxLength: 1000,
                      keyboardType: TextInputType.multiline,
                      inputFormatters: [SentenceStartCapitalizationFormatter()],
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText:
                            'Describe con detalle el lugar donde quieres recibir tu pedido.',
                        hintStyle: TextStyle(
                          fontSize: AppTheme.scaleText(context, 14),
                          color: AppTheme.textTertiary,
                          height: 1.5,
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: AppTheme.scale(
                            context,
                            AppTheme.spacing16,
                          ),
                          vertical: AppTheme.scale(context, AppTheme.spacing14),
                        ),
                        border: InputBorder.none,
                        counterText: '',
                      ),
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 15),
                        color: AppTheme.textPrimary,
                        height: 1.6,
                      ),
                    ),
                  ),
                  if (bloqueada) ...[
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    Text(
                      'No se puede editar la referencia porque esta ubicación '
                      'está vinculada a un pedido activo.',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 12),
                        color: AppTheme.errorColor,
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    Text(error, style: AppTheme.errorLabel),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildDetalleSection() {
    if (!_mostrarDetalle) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => _mostrarDetalle = true),
          icon: const Icon(LucideIcons.plus, size: AppTheme.icon16),
          label: const Text('Agregar calle y número (opcional)'),
          style: TextButton.styleFrom(foregroundColor: AppTheme.primaryColor),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _campoDetalle(_callePrincipalCtrl, 'Calle principal', 150),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
        _campoDetalle(_calleSecundariaCtrl, 'Calle secundaria', 150),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
        _campoDetalle(_numeroCasaCtrl, 'Número de casa', 20),
        if (_direccionBloqueada) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            'No se puede editar mientras esté vinculada a un pedido activo.',
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              color: AppTheme.errorColor,
            ),
          ),
        ],
      ],
    );
  }

  Widget _campoDetalle(
    TextEditingController controller,
    String label,
    int maxLength,
  ) {
    return TextField(
      controller: controller,
      enabled: !_direccionBloqueada,
      maxLength: maxLength,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius10),
        ),
      ),
      style: TextStyle(fontSize: AppTheme.scaleText(context, 15)),
    );
  }
}
