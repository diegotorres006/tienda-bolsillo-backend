import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/screens/descripcion_evidencia_viewer_screen.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Con pago en el local, esta sección muestra el método de entrega -- es una
/// reserva de retiro, no una transferencia que validar.
class EntregaDetalleComprobanteSection extends StatelessWidget {
  final Uint8List? comprobanteBytes;

  /// Fotos de la oferta, en orden -- referencia visual cuando no hay
  /// comprobante de transferencia (pago en el local). Con más de una,
  /// `ImageCarousel` se encarga de deslizar entre ellas.
  final List<String> ofertaImagenIds;
  final Future<Uint8List> Function(String id)? fetchOfertaImagen;

  /// Evidencia alternativa a la foto de la oferta, cuando ni el comprobante
  /// ni `ofertaImagenIds` trajeron nada -- mismo criterio que
  /// `OfertaPendienteCard._OfertaBg` del lado del cliente en Paga.
  final String? proformaPdfPath;
  final int? ofertaId;
  final String? descripcionEvidencia;

  final bool loading;
  final bool esPagoLocal;

  final bool esRetiroLocal;
  final bool canValidar;
  final bool canReenviar;
  final bool processingAction;
  final VoidCallback? onValidar;
  final VoidCallback? onAnular;
  final VoidCallback? onReenviar;

  final Widget? afterImage;

  const EntregaDetalleComprobanteSection({
    super.key,
    required this.comprobanteBytes,
    this.ofertaImagenIds = const [],
    this.fetchOfertaImagen,
    this.proformaPdfPath,
    this.ofertaId,
    this.descripcionEvidencia,
    required this.loading,
    required this.esPagoLocal,
    this.esRetiroLocal = false,
    required this.canValidar,
    this.canReenviar = false,
    required this.processingAction,
    this.onValidar,
    this.onAnular,
    this.onReenviar,
    this.afterImage,
  });

  String? get _descripcionTrim {
    final texto = descripcionEvidencia?.trim();
    return (texto != null && texto.isNotEmpty) ? texto : null;
  }

  @override
  Widget build(BuildContext context) {
    final bytes = comprobanteBytes;
    final tieneFotosOferta = bytes == null && ofertaImagenIds.isNotEmpty;
    // Válido para validar/aprobar con la foto de la oferta como única
    // referencia (pago en el local, sin comprobante que revisar) -- con el
    // carrusel no hay unos "bytes" únicos que pasarle al botón, así que
    // alcanza con que haya al menos una foto.
    final canValidarAhora =
        canValidar && !loading && (bytes != null || tieneFotosOferta);

    final showActions = canValidarAhora || canReenviar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        // La imagen va de borde a borde, sin padding horizontal ni
        // esquinas redondeadas — mismo estilo que la foto de "Armar
        // pedido" del lado del cliente.
        _buildComprobanteImage(context, bytes),
        if (afterImage != null) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing16),
            ),
            child: afterImage!,
          ),
        ],
        if (showActions)
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing12),
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (canValidarAhora) ...[
                  _ActionIcon(
                    icon: LucideIcons.shieldAlert,
                    label: esPagoLocal ? 'Cancelar' : 'Anular',
                    color: AppTheme.errorColor,
                    onTap: processingAction ? null : onAnular,
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                  _ActionIcon(
                    icon: LucideIcons.badgeCheck,
                    label: esPagoLocal ? 'Confirmar' : 'Aprobar',
                    color: AppTheme.successColor,
                    onTap: processingAction ? null : onValidar,
                  ),
                ],
                if (canReenviar) ...[
                  if (canValidarAhora)
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                  _ActionIcon(
                    icon: LucideIcons.upload,
                    label: 'Subir nuevo',
                    color: AppTheme.primaryColor,
                    onTap: onReenviar,
                  ),
                ],
              ],
            ),
          )
        else
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      ],
    );
  }

  /// Tocar el comprobante abre la evidencia a pantalla completa: zoom de la
  /// foto, el visor de PDF (con descarga), o el texto completo -- mismo
  /// criterio que `OfertaPendienteCard._heroTap` del lado del cliente en
  /// Paga, para que ver la oferta se sienta igual en ambas pantallas. No
  /// aplica cuando hay varias fotos: ahí `ImageCarousel` maneja su propio
  /// tap (ampliar) y su propio swipe (cambiar de foto).
  VoidCallback? _heroTap(BuildContext context, Uint8List? bytes) {
    if (bytes != null) {
      return () => AppImageViewer.showMemory(context, bytes);
    }
    if (proformaPdfPath != null && ofertaId != null) {
      return () => Navigator.pushNamed(
        context,
        AppRoutes.proformaViewer,
        arguments: ofertaId,
      );
    }
    final descripcion = _descripcionTrim;
    if (descripcion != null) {
      return () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DescripcionEvidenciaViewerScreen(texto: descripcion),
        ),
      );
    }
    return null;
  }

  Widget _buildComprobanteImage(BuildContext context, Uint8List? bytes) {
    final tieneFotosOferta = bytes == null && ofertaImagenIds.isNotEmpty;
    final showPdf =
        bytes == null && !tieneFotosOferta && proformaPdfPath != null;
    final descripcion = bytes == null && !tieneFotosOferta && !showPdf
        ? _descripcionTrim
        : null;
    final hasContent =
        bytes != null || tieneFotosOferta || showPdf || descripcion != null;

    final Widget imagen;
    if (tieneFotosOferta && fetchOfertaImagen != null) {
      // `ImageCarousel` maneja su propio tap y swipe -- sin GestureDetector
      // propio acá, para no competirle esos gestos (ver `_heroTap`). Mismo
      // encuadre (16:10) que el resto de los casos de esta sección.
      imagen = AspectRatio(
        aspectRatio: 16 / 10,
        child: ImageCarousel(
          imagenIds: ofertaImagenIds,
          fetch: fetchOfertaImagen!,
        ),
      );
    } else {
      imagen = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _heroTap(context, bytes),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: loading
              ? Container(
                  color: AppTheme.surfaceSubtle,
                  child: const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                  ),
                )
              : bytes != null
              ? BlurredCoverImage(image: MemoryImage(bytes))
              : showPdf
              // Solo vista previa -- sin gestos propios para que el tap
              // de arriba siga abriendo el visor completo.
              ? IgnorePointer(
                  child: PDFView(
                    filePath: proformaPdfPath!,
                    enableSwipe: false,
                    swipeHorizontal: false,
                    autoSpacing: false,
                    pageFling: false,
                    fitPolicy: FitPolicy.BOTH,
                  ),
                )
              : descripcion != null
              ? Container(
                  color: AppTheme.black,
                  alignment: Alignment.center,
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing16),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      descripcion,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.white,
                        fontWeight: FontWeight.w800,
                        fontSize: AppTheme.scaleText(context, 16),
                        height: 1.4,
                      ),
                    ),
                  ),
                )
              : Container(
                  color: AppTheme.surfaceSubtle,
                  child: const Center(
                    child: Icon(
                      LucideIcons.imageOff,
                      color: AppTheme.textTertiary,
                      size: AppTheme.icon32,
                    ),
                  ),
                ),
        ),
      );
    }

    return Stack(
      children: [
        imagen,
        if (!loading && hasContent && (esPagoLocal || esRetiroLocal))
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing8),
            left: AppTheme.scale(context, AppTheme.spacing8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (esPagoLocal) _ImageLabel(text: 'Pago en el local'),
                if (esPagoLocal && esRetiroLocal)
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                if (esRetiroLocal) _ImageLabel(text: 'Retiro en el local'),
              ],
            ),
          ),
      ],
    );
  }
}

class _ImageLabel extends StatelessWidget {
  final String text;

  const _ImageLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing10),
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      decoration: BoxDecoration(
        color: AppTheme.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: AppTheme.white,
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  const _ActionIcon({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = onTap == null
        ? AppTheme.textTertiary
        : (color ?? AppTheme.textSecondary);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius6),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing6),
          vertical: AppTheme.scale(context, AppTheme.spacing4),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppTheme.icon20, color: effectiveColor),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
            Text(
              label,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                fontWeight: FontWeight.w600,
                color: effectiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
