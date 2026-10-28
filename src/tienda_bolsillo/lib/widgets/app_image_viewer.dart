import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Visor de imágenes a pantalla completa con soporte para zoom y pan.
///
/// Uso:
///   AppImageViewer.showFile(context, File('/path/to/image.jpg'));
///   AppImageViewer.showUrl(context, 'https://example.com/img.jpg');
///   AppImageViewer.showMemory(context, bytes);
///   AppImageViewer.show(context, someImageProvider);
class AppImageViewer extends StatefulWidget {
  final ImageProvider imageProvider;

  const AppImageViewer._({required this.imageProvider});

  /// Abre el visor con una imagen local [File].
  static Future<void> showFile(BuildContext context, File file) =>
      _push(context, FileImage(file));

  /// Abre el visor con una imagen de red.
  static Future<void> showUrl(BuildContext context, String url) =>
      _push(context, NetworkImage(url));

  /// Abre el visor con una imagen en memoria.
  static Future<void> showMemory(BuildContext context, Uint8List bytes) =>
      _push(context, MemoryImage(bytes));

  /// Abre el visor con cualquier [ImageProvider].
  static Future<void> show(BuildContext context, ImageProvider provider) =>
      _push(context, provider);

  static Future<void> _push(BuildContext context, ImageProvider provider) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.transparent,
        pageBuilder: (_, _, _) => AppImageViewer._(imageProvider: provider),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 180),
      ),
    );
  }

  @override
  State<AppImageViewer> createState() => _AppImageViewerState();
}

class _AppImageViewerState extends State<AppImageViewer>
    with SingleTickerProviderStateMixin {
  final TransformationController _transform = TransformationController();
  late AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnim;
  TapDownDetails? _lastDoubleTapDetails;

  @override
  void initState() {
    super.initState();
    _zoomAnimController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 250),
        )..addListener(() {
          if (_zoomAnim != null) {
            _transform.value = _zoomAnim!.value;
          }
        });
  }

  @override
  void dispose() {
    _transform.dispose();
    _zoomAnimController.dispose();
    super.dispose();
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    _lastDoubleTapDetails = details;
  }

  void _handleDoubleTap() {
    final currentScale = _transform.value.getMaxScaleOnAxis();
    final Matrix4 target;

    if (currentScale > 1.5) {
      target = Matrix4.identity();
    } else {
      // Zoom 3x centrado en el punto tocado
      final pos = _lastDoubleTapDetails?.localPosition ?? Offset.zero;
      target = Matrix4.identity()
        ..translateByDouble(-pos.dx * 2.0, -pos.dy * 2.0, 0.0, 1.0)
        ..scaleByDouble(3.0, 3.0, 1.0, 1.0);
    }

    _zoomAnim = Matrix4Tween(begin: _transform.value, end: target).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeInOut),
    );
    _zoomAnimController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: AppTheme.black.withValues(alpha: 0.93),
      body: Stack(
        children: [
          // Imagen interactiva con pinch/pan/doble-tap
          Positioned.fill(
            child: GestureDetector(
              onDoubleTapDown: _handleDoubleTapDown,
              onDoubleTap: _handleDoubleTap,
              onTap: () {
                // Tap simple fuera del zoom → cerrar
                if (_transform.value.getMaxScaleOnAxis() <= 1.01) {
                  Navigator.of(context).pop();
                }
              },
              child: InteractiveViewer(
                transformationController: _transform,
                minScale: 0.5,
                maxScale: 6.0,
                clipBehavior: Clip.none,
                child: Center(
                  child: Image(
                    image: widget.imageProvider,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.imageOff,
                          color: AppTheme.white,
                          size: AppTheme.icon64,
                        ),
                        SizedBox(
                          height: AppTheme.scale(context, AppTheme.spacing12),
                        ),
                        Text(
                          'No se pudo cargar la imagen',
                          style: TextStyle(
                            color: AppTheme.white,
                            fontSize: AppTheme.scaleText(context, 14),
                          ),
                        ),
                      ],
                    ),
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return Center(
                        child: CircularProgressIndicator(
                          value: loadingProgress.expectedTotalBytes != null
                              ? loadingProgress.cumulativeBytesLoaded /
                                    loadingProgress.expectedTotalBytes!
                              : null,
                          color: AppTheme.white,
                          strokeWidth: 2,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

          // Botón cerrar
          Positioned(
            top: topPadding + AppTheme.scale(context, AppTheme.spacing8),
            right: AppTheme.scale(context, AppTheme.spacing12),
            child: _ViewerButton(
              icon: LucideIcons.x,
              onTap: () => Navigator.of(context).pop(),
              backgroundColor: AppTheme.overlayMedium,
            ),
          ),

          // Hint de gestos en la parte inferior
          Positioned(
            bottom: bottomPadding + AppTheme.scale(context, AppTheme.spacing12),
            left: 0,
            right: 0,
            child: Center(
              child: Text(
                'Pellizca para zoom  ·  Doble toque para acercar',
                style: TextStyle(
                  color: AppTheme.white,
                  fontSize: AppTheme.scaleText(context, 12),
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewerButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color backgroundColor;

  const _ViewerButton({
    required this.icon,
    required this.onTap,
    this.backgroundColor = AppTheme.overlayFaint,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing9)),
          child: Icon(icon, color: AppTheme.white, size: AppTheme.icon20),
        ),
      ),
    );
  }
}

/// Widget auxiliar que agrega un botón de pantalla completa sobre cualquier imagen.
///
/// No incluye GestureDetector externo — el widget padre es responsable del tap
/// principal (cambiar foto, navegar, etc.). El ícono de pantalla completa tiene
/// su propio GestureDetector que gana el arena y no propaga al padre.
class ViewableImage extends StatelessWidget {
  final ImageProvider imageProvider;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final bool showFullscreenIcon;

  const ViewableImage({
    super.key,
    required this.imageProvider,
    this.height,
    this.borderRadius = 10,
    this.fit = BoxFit.cover,
    this.showFullscreenIcon = true,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Image(
              image: imageProvider,
              fit: fit,
              errorBuilder: (_, _, _) => Container(
                color: AppTheme.surfaceSubtle,
                child: const Center(
                  child: Icon(
                    LucideIcons.imageOff,
                    color: AppTheme.textTertiary,
                    size: AppTheme.icon36,
                  ),
                ),
              ),
            ),
          ),
        ),

        if (showFullscreenIcon)
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing8),
            right: AppTheme.scale(context, AppTheme.spacing8),
            child: ImageZoomButton(
              onTap: () => AppImageViewer.show(context, imageProvider),
            ),
          ),
      ],
    );
  }
}

class ImageZoomButton extends StatelessWidget {
  final VoidCallback? onTap;

  const ImageZoomButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing6)),
        decoration: BoxDecoration(
          color: AppTheme.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(AppTheme.radius5),
        ),
        child: const Icon(
          LucideIcons.fullscreen,
          color: AppTheme.white,
          size: AppTheme.icon18,
        ),
      ),
    );
  }
}
