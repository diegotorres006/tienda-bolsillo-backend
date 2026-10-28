import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/service/geocoding_service.dart';
import 'package:tienda_bolsillo/utils/gps_location.dart';
import 'package:tienda_bolsillo/utils/location_utils.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';

/// Selector de ubicación en pantalla completa: el pin queda fijo en el
/// centro de la pantalla y el usuario mueve el mapa debajo (arrastrando,
/// buscando una dirección, centrando por GPS o pegando un enlace de Google
/// Maps) hasta dejarlo donde corresponde.
///
/// Pantalla completa (no bottom sheet, a diferencia del resto de
/// selectores de la app) porque el pan omnidireccional del mapa necesita
/// el viewport entero sin competir por el gesto vertical con un
/// `DraggableScrollableSheet`.
class LocationPickerScreen extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;

  const LocationPickerScreen({super.key, this.initialLat, this.initialLng});

  static Future<({double lat, double lng})?> show(
    BuildContext context, {
    double? initialLat,
    double? initialLng,
  }) {
    return Navigator.of(context).push<({double lat, double lng})?>(
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initialLat: initialLat,
          initialLng: initialLng,
        ),
      ),
    );
  }

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  late final MapController _mapController;
  late final ValueNotifier<LatLng> _center;
  final GeocodingService _geocodingService = GeocodingService();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  Timer? _debounce;
  List<GeocodingSuggestion> _suggestions = [];
  bool _searching = false;
  bool _locating = false;

  bool get _hasInitial =>
      widget.initialLat != null && widget.initialLng != null;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _center = ValueNotifier(
      _hasInitial
          ? LatLng(widget.initialLat!, widget.initialLng!)
          : const LatLng(cuencaLat, cuencaLon),
    );
    if (!_hasInitial) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _tryCenterOnGps(silent: true),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _mapController.dispose();
    _center.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _tryCenterOnGps({required bool silent}) async {
    // Silencioso = solo auto-centra si el permiso ya estaba concedido; jamás
    // dispara el diálogo de permiso del SO sin que el usuario haya tocado
    // nada al abrir la pantalla.
    if (silent && !await hasLocationPermissionGranted()) return;
    setState(() => _locating = true);
    try {
      final pos = await captureCurrentPosition();
      if (!mounted) return;
      _moveTo(LatLng(pos.latitude, pos.longitude), zoom: 17);
    } on GpsCaptureException catch (e) {
      if (!mounted || silent) return;
      _showGpsError(e.failure);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _showGpsError(GpsCaptureFailure failure) {
    final message = switch (failure) {
      GpsCaptureFailure.permissionDeniedForever =>
        'Habilita el permiso de ubicación en la configuración de tu dispositivo para centrar el mapa en tu posición actual.',
      GpsCaptureFailure.permissionDenied =>
        'Se necesita el permiso de ubicación para centrar el mapa en tu posición actual.',
      GpsCaptureFailure.positionUnavailable =>
        'No se pudo obtener tu ubicación actual. Asegúrate de tener el GPS activo e intenta de nuevo.',
    };
    AppDialog.blocked(
      context,
      title: failure == GpsCaptureFailure.positionUnavailable
          ? 'Error de ubicación'
          : 'Permiso denegado',
      message: message,
      icon: LucideIcons.circleAlert,
    );
  }

  void _moveTo(LatLng target, {double zoom = 17}) {
    _center.value = target;
    _mapController.move(target, zoom);
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 3) {
      setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(
      const Duration(milliseconds: 600),
      () => _runSearch(query),
    );
  }

  Future<void> _runSearch(String query) async {
    setState(() => _searching = true);
    try {
      final results = await _geocodingService.search(query);
      if (!mounted) return;
      setState(() => _suggestions = results);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _selectSuggestion(GeocodingSuggestion s) {
    _moveTo(LatLng(s.lat, s.lng));
    _searchCtrl.text = s.label;
    _searchFocus.unfocus();
    setState(() => _suggestions = []);
  }

  Future<void> _abrirDialogoLink() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
        ),
        titlePadding: AppTheme.dialogTitlePadding,
        contentPadding: AppTheme.dialogContentPadding,
        actionsPadding: AppTheme.dialogActionsPadding,
        title: const Text(
          'Pegar enlace de Google Maps',
          style: AppTheme.titleSmall,
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://www.google.com/maps/...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Usar enlace'),
          ),
        ],
      ),
    );
    if (url == null || url.isEmpty || !mounted) return;
    final coords = parseLatLngFromGoogleMapsLink(url);
    if (coords == null) {
      AppDialog.blocked(
        context,
        title: 'Enlace no reconocido',
        message:
            'No se pudieron extraer coordenadas del enlace. Los links cortos (maps.app.goo.gl) no funcionan para esto — ábrelo primero y copia la URL completa de la barra de direcciones.',
        icon: LucideIcons.circleAlert,
      );
      return;
    }
    final (lat, lng) = coords;
    _moveTo(LatLng(lat, lng));
  }

  void _confirmar() {
    final c = _center.value;
    Navigator.pop(context, (lat: c.latitude, lng: c.longitude));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _center.value,
                initialZoom: _hasInitial ? 17 : 13,
                interactionOptions: const InteractionOptions(
                  flags:
                      InteractiveFlag.drag |
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.doubleTapZoom |
                      InteractiveFlag.scrollWheelZoom,
                ),
                onPositionChanged: (camera, hasGesture) {
                  if (hasGesture) _center.value = camera.center;
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.tiendabolsillo.app',
                ),
                const RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
            IgnorePointer(
              child: ExcludeSemantics(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: AppTheme.icon40),
                    child: Icon(
                      LucideIcons.mapPin,
                      size: AppTheme.icon40,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: AppTheme.spacing12,
              left: AppTheme.spacing12,
              right: AppTheme.spacing12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _CircleIconButton(
                        icon: LucideIcons.x,
                        tooltip: 'Cancelar y volver',
                        onTap: () => Navigator.pop(context),
                      ),
                      SizedBox(width: AppTheme.spacing9),
                      Expanded(child: _buildSearchField()),
                      SizedBox(width: AppTheme.spacing9),
                      _CircleIconButton(
                        icon: LucideIcons.link,
                        tooltip: 'Pegar enlace de Google Maps',
                        onTap: _abrirDialogoLink,
                      ),
                    ],
                  ),
                  if (_suggestions.isNotEmpty) _buildSuggestionsList(),
                ],
              ),
            ),
            Positioned(
              left: AppTheme.spacing18,
              right: AppTheme.spacing18,
              bottom: AppTheme.spacing18,
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _RecenterFab(
                      loading: _locating,
                      onTap: () => _tryCenterOnGps(silent: false),
                    ),
                    SizedBox(height: AppTheme.spacing12),
                    ValueListenableBuilder<LatLng>(
                      valueListenable: _center,
                      builder: (context, value, child) => Padding(
                        padding: EdgeInsets.only(bottom: AppTheme.spacing6),
                        child: Text(
                          'Lat: ${value.latitude.toStringAsFixed(6)}  '
                          'Lng: ${value.longitude.toStringAsFixed(6)}',
                          style: AppTheme.caption,
                        ),
                      ),
                    ),
                    CustomButton(text: 'Confirmar', onPressed: _confirmar),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
        boxShadow: AppTheme.shadowMedium,
      ),
      child: TextField(
        controller: _searchCtrl,
        focusNode: _searchFocus,
        onChanged: _onSearchChanged,
        textInputAction: TextInputAction.search,
        style: AppTheme.bodyMedium,
        decoration: InputDecoration(
          hintText: 'Buscar dirección',
          hintStyle: AppTheme.bodyMuted,
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: AppTheme.spacing18,
            vertical: AppTheme.spacing12,
          ),
          prefixIcon: Icon(
            LucideIcons.search,
            size: AppTheme.icon18,
            color: AppTheme.textSecondary,
          ),
          suffixIcon: _searching
              ? Padding(
                  padding: EdgeInsets.all(AppTheme.spacing12),
                  child: SizedBox(
                    width: AppTheme.icon16,
                    height: AppTheme.icon16,
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildSuggestionsList() {
    return Container(
      margin: EdgeInsets.only(top: AppTheme.spacing6),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        boxShadow: AppTheme.shadowMedium,
      ),
      constraints: const BoxConstraints(maxHeight: 240),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: ListView.separated(
          shrinkWrap: true,
          padding: EdgeInsets.symmetric(vertical: AppTheme.spacing6),
          itemCount: _suggestions.length,
          separatorBuilder: (context, index) =>
              Divider(height: 1, color: AppTheme.border),
          itemBuilder: (_, i) {
            final s = _suggestions[i];
            return ListTile(
              dense: true,
              leading: Icon(
                LucideIcons.mapPin,
                size: AppTheme.icon18,
                color: AppTheme.primaryColor,
              ),
              title: Text(
                s.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.bodySmall,
              ),
              onTap: () => _selectSuggestion(s),
            );
          },
        ),
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CircleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppTheme.overlayStrong,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: AppTheme.minTouchTarget,
            height: AppTheme.minTouchTarget,
            child: Icon(icon, size: AppTheme.icon20, color: AppTheme.white),
          ),
        ),
      ),
    );
  }
}

class _RecenterFab extends StatelessWidget {
  final bool loading;
  final VoidCallback onTap;

  const _RecenterFab({required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Centrar en mi ubicación actual',
      child: Material(
        color: AppTheme.overlayStrong,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: loading ? null : onTap,
          child: SizedBox(
            width: AppTheme.minTouchTarget,
            height: AppTheme.minTouchTarget,
            child: loading
                ? Padding(
                    padding: EdgeInsets.all(AppTheme.spacing15),
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(AppTheme.white),
                    ),
                  )
                : Icon(
                    LucideIcons.crosshair,
                    size: AppTheme.icon20,
                    color: AppTheme.primaryColor,
                  ),
          ),
        ),
      ),
    );
  }
}
