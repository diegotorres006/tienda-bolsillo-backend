import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/banner_model.dart';
import 'package:tienda_bolsillo/models/calificacion_api_model.dart';
import 'package:tienda_bolsillo/models/proveedor_model.dart';
import 'package:tienda_bolsillo/screens/ayuda_soporte_screen.dart';
import 'package:tienda_bolsillo/service/banner_service.dart';
import 'package:tienda_bolsillo/service/calificacion_service.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/collapsed_section_strip.dart';
import 'package:tienda_bolsillo/widgets/publicidad_banner.dart';
import 'package:tienda_bolsillo/models/metricas_negocio_model.dart';
import 'package:tienda_bolsillo/screens/metricas_proveedor_screen.dart';
import 'package:tienda_bolsillo/widgets/provider/metricas_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Home del proveedor: tab propia, separada de "Mis ofertas" (donde vive el
/// listado de pedidos por responder). Resume la operación del día.

class ProviderHomeScreen extends StatefulWidget {
  const ProviderHomeScreen({super.key});

  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen> {
  final _proveedorService = ProveedorService();
  final _calificacionService = CalificacionService();
  final _bannerService = BannerService();

  ProveedorResponse? _proveedor;
  CalificacionPromedioResponse? _promedio;
  List<BannerModel> _banners = [];
  MetricasNegocio? _metricas;
  bool _cargandoMetricas = true;
  bool _metricasExpandida = false;

  @override
  void initState() {
    super.initState();
    _loadProveedor();
    _loadPromedio();
    _loadBanners();
    _loadMetricas();
  }

  @override
  void dispose() {
    _proveedorService.dispose();
    _calificacionService.dispose();
    _bannerService.dispose();
    super.dispose();
  }

  Future<void> _loadProveedor() async {
    try {
      final proveedor = await _proveedorService.getAuthenticatedProvider();
      if (!mounted) return;
      setState(() => _proveedor = proveedor);
    } catch (_) {}
  }

  Future<void> _loadPromedio() async {
    try {
      final promedio = await _calificacionService.getMiPromedio();
      if (!mounted) return;
      setState(() => _promedio = promedio);
    } catch (_) {}
  }

  Future<void> _loadBanners() async {
    try {
      final banners = await _bannerService.getActiveBanners();
      if (!mounted) return;
      setState(() => _banners = banners);
    } catch (_) {}
  }

  Future<void> _loadMetricas() async {
    final metricas = await _proveedorService.getMisMetricas();
    if (!mounted) return;
    setState(() {
      _metricas = metricas;
      _cargandoMetricas = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final storeName =
        _proveedor?.nombreComercial ?? _proveedor?.razonSocial ?? 'Mi Tienda';

    return Scaffold(
      backgroundColor: AppTheme.white,
      body: SafeArea(
        top: false,

        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxHeight < 700;
            final horizontalPadding = AppTheme.scale(
              context,
              isCompact ? AppTheme.spacing12 : AppTheme.spacing16,
            );

            // Column normal, no CustomScrollView: nada de esta pantalla
            // necesita scroll (el banner y el gráfico llenan el resto del
            // alto disponible vía Expanded) y un `SliverFillRemaining` no
            // puede contener un `LayoutBuilder` en su subárbol — Flutter le
            // pide dimensiones intrínsecas a sus hijos para dimensionarse, y
            // LayoutBuilder (la raíz de MetricasCard) las rechaza
            // explícitamente ("LayoutBuilder does not support returning
            // intrinsic dimensions").
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    isCompact
                        ? AppTheme.scale(context, AppTheme.spacing8)
                        : AppTheme.scale(context, AppTheme.spacing12),
                    horizontalPadding,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            icon: const Icon(LucideIcons.share2),
                            color: AppTheme.textTertiary,
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Compartir app',
                            onPressed: () => AppDialog.comingSoon(
                              context,
                              message:
                                  'Pronto podrás compartir tienda bolsillo con tus contactos.',
                            ),
                          ),
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                          if (_promedio != null && _promedio!.total > 0) ...[
                            const Icon(
                              LucideIcons.star,
                              color: AppTheme.ratingStar,
                              size: AppTheme.icon16,
                            ),
                            SizedBox(
                              width: AppTheme.scale(context, AppTheme.spacing4),
                            ),
                            Text(
                              _promedio!.promedio.toStringAsFixed(1),
                              style: AppTheme.bodyMuted,
                            ),
                          ] else
                            const Text(
                              'Así va tu tienda hoy',
                              style: AppTheme.bodyMuted,
                            ),
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing12),
                          ),
                          IconButton(
                            icon: const Icon(LucideIcons.circleHelp),
                            color: AppTheme.textTertiary,
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Ayuda / soporte',
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AyudaSoporteScreen(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      Text(
                        'Hola',
                        textAlign: TextAlign.center,
                        style: AppTheme.bodyMuted,
                      ),
                      Text(
                        storeName,
                        textAlign: TextAlign.center,
                        style: AppTheme.displayLarge.copyWith(
                          fontSize: AppTheme.scaleText(context, 16),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: isCompact
                          ? AppTheme.scale(context, AppTheme.spacing8)
                          : AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: PublicidadBanner(
                            banners: _banners,
                            expand: true,
                          ),
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        if (_metricasExpandida)
                          Expanded(
                            child: MetricasCard(
                              metricas: _metricas,
                              cargando: _cargandoMetricas,
                              compact: isCompact,
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const MetricasProveedorScreen(),
                                  ),
                                );
                                // El detalle permite cambiar el rango; al
                                // volver la tarjeta debe seguir mostrando
                                // sus 30 días.
                                _loadMetricas();
                              },
                              onCollapse: () =>
                                  setState(() => _metricasExpandida = false),
                            ),
                          )
                        else
                          CollapsedSectionStrip(
                            label: 'Mostrar métricas',
                            onTap: () =>
                                setState(() => _metricasExpandida = true),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
