import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Carrusel de las fotos de un pedido o de una oferta.
///
/// Recibe ids y no bytes porque las imágenes se piden una por una al backend;
/// las baja a medida que el usuario desliza, para no traer diez fotos cuando
/// casi siempre se mira la primera. Con una sola foto se comporta igual que
/// la vista anterior de imagen única, así que las pantallas que muestran un
/// pedido viejo no cambian.
class ImageCarousel extends StatefulWidget {
  final List<String> imagenIds;

  final Future<Uint8List> Function(String id) fetch;
  final double? height;
  final double? bottomInset;
  final BoxFit fit;

  const ImageCarousel({
    super.key,
    required this.imagenIds,
    required this.fetch,
    this.height,
    this.bottomInset,
    this.fit = BoxFit.contain,
  });

  @override
  State<ImageCarousel> createState() => _ImageCarouselState();
}

class _ImageCarouselState extends State<ImageCarousel> {
  final PageController _pageController = PageController();
  final Map<String, Uint8List> _cache = {};
  int _actual = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<Uint8List> _bytes(String id) async {
    final guardada = _cache[id];
    if (guardada != null) return guardada;
    final bytes = await widget.fetch(id);
    _cache[id] = bytes;
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.imagenIds.isEmpty) return const SizedBox.shrink();

    final pager = Stack(
      children: [
        PageView.builder(
          controller: _pageController,
          itemCount: widget.imagenIds.length,
          onPageChanged: (i) => setState(() => _actual = i),
          itemBuilder: (_, i) => _Pagina(
            key: ValueKey(widget.imagenIds[i]),
            cargar: () => _bytes(widget.imagenIds[i]),
            fit: widget.fit,
          ),
        ),

        CarouselIndicator(
          itemCount: widget.imagenIds.length,
          current: _actual,
          bottomInset: widget.bottomInset,
        ),
      ],
    );

    if (widget.height == null) return pager;

    return SizedBox(
      height: AppTheme.scale(context, widget.height!),
      width: double.infinity,
      child: pager,
    );
  }
}

class CarouselIndicator extends StatelessWidget {
  final int itemCount;
  final int current;

  final double? bottomInset;

  const CarouselIndicator({
    super.key,
    required this.itemCount,
    required this.current,
    this.bottomInset,
  });

  @override
  Widget build(BuildContext context) {
    if (itemCount <= 1) return const SizedBox.shrink();

    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: AppTheme.scale(context, bottomInset ?? AppTheme.spacing12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < itemCount; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing3),
                  ),
                  width: AppTheme.scale(context, 8),
                  height: AppTheme.scale(context, 8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.white.withValues(
                      alpha: i == current ? 1 : 0.45,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.black.withValues(alpha: 0.35),
                        blurRadius: 2,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),

        // Flecha de deslizar: solo del lado donde hay otra foto a la que
        // ir, para que la pista no invite a deslizar contra un límite.
        if (current > 0)
          const _SwipeHint(icon: LucideIcons.chevronLeft, left: true),
        if (current < itemCount - 1)
          const _SwipeHint(icon: LucideIcons.chevronRight, left: false),
      ],
    );
  }
}

class _SwipeHint extends StatelessWidget {
  final IconData icon;
  final bool left;

  const _SwipeHint({required this.icon, required this.left});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left ? AppTheme.scale(context, AppTheme.spacing8) : null,
      right: left ? null : AppTheme.scale(context, AppTheme.spacing8),
      top: 0,
      bottom: 0,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing8)),
            decoration: BoxDecoration(
              color: AppTheme.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: AppTheme.scale(context, AppTheme.icon24),
              color: AppTheme.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _Pagina extends StatefulWidget {
  final Future<Uint8List> Function() cargar;
  final BoxFit fit;

  const _Pagina({super.key, required this.cargar, this.fit = BoxFit.contain});

  @override
  State<_Pagina> createState() => _PaginaState();
}

class _PaginaState extends State<_Pagina> {
  late final Future<Uint8List> _future = widget.cargar();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            color: AppTheme.surfaceSubtle,
            child: const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            color: AppTheme.surfaceSubtle,
            child: const Center(
              child: Icon(
                Icons.image_not_supported_outlined,
                color: AppTheme.textTertiary,
              ),
            ),
          );
        }
        final bytes = snapshot.data!;
        return Semantics(
          button: true,
          label: 'Ver la foto en grande',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => AppImageViewer.showMemory(context, bytes),
            child: BlurredCoverImage(
              image: MemoryImage(bytes),
              fit: widget.fit,
            ),
          ),
        );
      },
    );
  }
}
