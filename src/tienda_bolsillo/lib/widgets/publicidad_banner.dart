import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/banner_model.dart';
import 'package:tienda_bolsillo/service/banner_service.dart';
import 'package:tienda_bolsillo/widgets/auto_aspect_ratio_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Banner de publicidad para el Home (proveedor y cliente). Si hay varios
/// banners activos, rota automáticamente entre ellos cada
/// [AppTheme.bannerAutoScrollInterval] (crossfade) y el usuario puede
/// recorrerlos a voluntad deslizando o con las flechas.
///
/// El carrusel se implementa con [AnimatedSwitcher] en vez de [PageView] a
/// propósito: un [PageView] es un Viewport, y los Viewport no soportan
/// dimensiones intrínsecas — eso revienta cuando [expand] va dentro de un
/// `SliverFillRemaining`, que sí las necesita para calcular cuánto espacio
/// ocupar. La navegación manual se resuelve con gestos + flechas sobre el
/// mismo crossfade, sin Viewport de por medio.
class PublicidadBanner extends StatefulWidget {
  final List<BannerModel> banners;
  final bool compact;

  /// Cuando es true, el banner no impone su propio alto fijo: llena lo que
  /// le dé el padre (pensado para ir como último elemento de un
  /// `SliverFillRemaining`, así ocupa el espacio libre de la pantalla en vez
  /// de dejarlo en blanco). Ignora [compact] en ese caso.
  final bool expand;

  const PublicidadBanner({
    super.key,
    required this.banners,
    this.compact = false,
    this.expand = false,
  });

  @override
  State<PublicidadBanner> createState() => _PublicidadBannerState();
}

class _PublicidadBannerState extends State<PublicidadBanner> {
  Timer? _autoScrollTimer;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _startAutoScrollIfNeeded();
  }

  @override
  void didUpdateWidget(PublicidadBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.banners.length != widget.banners.length) {
      _autoScrollTimer?.cancel();
      _currentPage = 0;
      _startAutoScrollIfNeeded();
    }
  }

  void _startAutoScrollIfNeeded() {
    if (widget.banners.length < 2) return;
    _autoScrollTimer = Timer.periodic(AppTheme.bannerAutoScrollInterval, (_) {
      if (!mounted) return;
      setState(() => _currentPage = (_currentPage + 1) % widget.banners.length);
    });
  }

  // Reinicia la cuenta regresiva del auto-scroll tras una navegación manual
  // -- si no, el carrusel podía saltar de nuevo un segundo después de que
  // el usuario acababa de elegir a dónde ir.
  void _goToPage(int index) {
    if (widget.banners.length < 2) return;
    final total = widget.banners.length;
    setState(() => _currentPage = ((index % total) + total) % total);
    _autoScrollTimer?.cancel();
    _startAutoScrollIfNeeded();
  }

  void _goToNext() => _goToPage(_currentPage + 1);

  void _goToPrevious() => _goToPage(_currentPage - 1);

  void _handleSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity < -200) {
      _goToNext();
    } else if (velocity > 200) {
      _goToPrevious();
    }
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.banners.isEmpty) return const SizedBox.shrink();

    final content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      child: _BannerImage(
        key: ValueKey(_currentPage),
        banner: widget.banners[_currentPage],
      ),
    );

    final stack = GestureDetector(
      onHorizontalDragEnd: _handleSwipe,
      child: Stack(
        // Solo importa para el hijo no-Positioned del caso !expand
        // (`content`): lo fuerza a llenar el SizedBox de alto fijo, igual
        // que cuando era su hijo directo. En el caso expand todos los
        // hijos son Positioned, así que este fit no les afecta.
        fit: StackFit.expand,
        children: [
          if (widget.expand)
            // Positioned.fill en vez de darle un alto explícito a la
            // imagen: un hijo Positioned queda excluido del cálculo de
            // dimensiones intrínsecas de Stack, que es justo lo que
            // SliverFillRemaining consulta para dimensionarse — un alto
            // "infinito" ahí revienta esa consulta ('height.isFinite' no
            // es true), aunque en el layout real sí sea válido llenar el
            // espacio disponible. Sin Center: así el contenido recibe
            // constraints tight (el tamaño real del Stack) y BoxFit.cover
            // llena todo el espacio recortando lo que sobre, en vez de
            // dejar que el AspectRatio real de la imagen deje franjas
            // vacías cuando su proporción no coincide con la del banner.
            Positioned.fill(child: content)
          else
            content,
          ..._buildNavigationOverlay(context),
        ],
      ),
    );

    if (widget.expand) {
      return SizedBox(width: double.infinity, child: stack);
    }

    final height = AppTheme.scale(
      context,
      widget.compact ? AppTheme.bannerHeightCompact : AppTheme.bannerHeight,
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: SizedBox(height: height, width: double.infinity, child: stack),
    );
  }

  List<Widget> _buildNavigationOverlay(BuildContext context) {
    if (widget.banners.length < 2) return const [];
    return [
      Positioned(
        left: AppTheme.scale(context, AppTheme.spacing4),
        top: 0,
        bottom: 0,
        child: Center(
          child: _NavArrow(icon: LucideIcons.chevronLeft, onTap: _goToPrevious),
        ),
      ),
      Positioned(
        right: AppTheme.scale(context, AppTheme.spacing4),
        top: 0,
        bottom: 0,
        child: Center(
          child: _NavArrow(icon: LucideIcons.chevronRight, onTap: _goToNext),
        ),
      ),
      Positioned(
        bottom: AppTheme.scale(context, AppTheme.spacing8),
        left: 0,
        right: 0,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(widget.banners.length, (i) {
              final active = i == _currentPage;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing3),
                ),
                width: AppTheme.scale(context, active ? 16 : 6),
                height: AppTheme.scale(context, 6),
                decoration: BoxDecoration(
                  color: active
                      ? AppTheme.white
                      : AppTheme.white.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(AppTheme.radius3),
                ),
              );
            }),
          ),
        ),
      ),
    ];
  }
}

class _NavArrow extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _NavArrow({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      // Más transparente que el hint de image_carousel.dart a propósito:
      // acá el círculo va encima de la imagen del banner (contenido real
      // del anunciante), no de una foto de producto genérica -- taparla
      // demasiado esconde precios/textos que el negocio sí quiere que se
      // vean.
      color: AppTheme.black.withValues(alpha: 0.06),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing6)),
          child: Icon(
            icon,
            size: AppTheme.scale(context, AppTheme.icon18),
            color: AppTheme.white,
          ),
        ),
      ),
    );
  }
}

class _BannerImage extends StatefulWidget {
  final BannerModel banner;

  const _BannerImage({super.key, required this.banner});

  @override
  State<_BannerImage> createState() => _BannerImageState();
}

class _BannerImageState extends State<_BannerImage> {
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = BannerService().getBannerImageBytes(widget.banner.id);
  }

  @override
  void didUpdateWidget(_BannerImage old) {
    super.didUpdateWidget(old);
    if (old.banner.id != widget.banner.id) {
      _bytes = BannerService().getBannerImageBytes(widget.banner.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        return AutoAspectRatioImage(
          key: ValueKey(widget.banner.id),
          bytes: snap.data!,
          fallbackAspectRatio: AppTheme.bannerAspectRatio,
        );
      },
    );
  }
}
