import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/estado_chip.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class OfertaCard extends StatelessWidget {
  final OfertaOrdenada oferta;
  final int rank;
  final String timeAgoText;
  final VoidCallback onTap;

  const OfertaCard({
    super.key,
    required this.oferta,
    required this.rank,
    required this.timeAgoText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final providerName =
        oferta.proveedor?.nombreComercial ??
        oferta.proveedor?.razonSocial ??
        'Negocio';

    return Material(
      color: AppTheme.white,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: AppTheme.surfaceSubtle,
                width: AppTheme.scale(context, 6),
              ),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing12),
            AppTheme.scale(context, AppTheme.spacing12),
            AppTheme.scale(context, AppTheme.spacing14),
            AppTheme.scale(context, AppTheme.spacing12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _OfertaImage(
                imagenId: oferta.imagenId,
                providerName: providerName,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
              Expanded(child: _buildBody(context, providerName)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, String providerName) {
    final address = oferta.local?.direccionResumida;
    final distanciaKm = oferta.distanciaConduccionKm;
    final esPorCarretera = oferta.modoCalculoDistancia == 'google_driving';
    final distanciaText = distanciaKm != null
        ? distanciaKm < 1
              ? '${(distanciaKm * 1000).toStringAsFixed(0)} m'
              : '${distanciaKm.toStringAsFixed(1)} km'
        : null;
    final productCount = oferta.detalles.length;
    final isAhora = timeAgoText == 'Ahora';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          providerName,
          style: AppTheme.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
        EstadoChip(
          label: oferta.estaAceptada ? 'Aceptada' : 'Activa',
          color: oferta.estaAceptada
              ? AppTheme.successColor
              : AppTheme.primaryColor,
        ),

        if (address != null || distanciaText != null) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          Row(
            children: [
              if (address != null) ...[
                Icon(
                  LucideIcons.mapPin,
                  size: AppTheme.scale(context, 11),
                  color: AppTheme.overlayMedium,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing2)),
                Expanded(
                  child: Text(
                    address,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      color: AppTheme.overlayMedium,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              if (distanciaText != null) ...[
                if (address != null)
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
                Icon(
                  esPorCarretera ? LucideIcons.car : LucideIcons.ruler,
                  size: AppTheme.scale(context, 11),
                  color: AppTheme.overlayMedium,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  distanciaText,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    color: AppTheme.overlayMedium,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ],

        SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              oferta.estaAceptada
                  ? '\$${oferta.montoMostrado.toStringAsFixed(2)}'
                  : '\$${oferta.totalMinimo.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 18),
                fontWeight: FontWeight.w800,
                color: AppTheme.primaryColor,
              ),
            ),
            if (!oferta.estaAceptada) ...[
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
              Text(
                'desde',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 12),
                  color: AppTheme.overlayMedium,
                ),
              ),
            ],
          ],
        ),

        SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),

        Wrap(
          spacing: AppTheme.scale(context, AppTheme.spacing6),
          runSpacing: AppTheme.scale(context, AppTheme.spacing4),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (productCount > 0)
              _Pill(
                label: '$productCount producto${productCount != 1 ? "s" : ""}',
              ),
            if (oferta.tieneProforma)
              GestureDetector(
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.proformaViewer,
                  arguments: oferta.id,
                ),
                child: const _Pill(label: 'Ver proforma'),
              ),
            ..._deliveryPills(),
            if (!isAhora)
              Text(
                'hace $timeAgoText',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 12),
                  color: AppTheme.overlayMedium,
                ),
              ),
          ],
        ),

        if (oferta.descripcionEvidencia != null &&
            oferta.descripcionEvidencia!.trim().isNotEmpty) ...[
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            oferta.descripcionEvidencia!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              color: AppTheme.overlayMedium,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _deliveryPills() {
    final retiro = oferta.logistica.retiroTienda;
    final envio = oferta.logistica.envioDomicilio;
    return [
      if (retiro != null)
        _Pill(
          label: retiro.recargo == 0
              ? 'Retiro gratis'
              : 'Retiro +\$${retiro.recargo.toStringAsFixed(0)}',
          accent: retiro.recargo == 0,
        ),
      if (envio != null)
        _Pill(
          label: envio.recargo == 0
              ? 'Envío gratis'
              : 'Envío +\$${envio.recargo.toStringAsFixed(0)}',
          accent: envio.recargo == 0,
        ),
    ];
  }
}

// ── Imagen expandible ─────────────────────────────────────────────────────────

class _OfertaImage extends StatefulWidget {
  final String? imagenId;
  final String providerName;

  const _OfertaImage({this.imagenId, required this.providerName});

  @override
  State<_OfertaImage> createState() => _OfertaImageState();
}

class _OfertaImageState extends State<_OfertaImage> {
  late final OfertaService _ofertaService;
  late final Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _ofertaService = OfertaService();
    _future = _loadImage();
  }

  Future<Uint8List?> _loadImage() async {
    if (widget.imagenId == null) return null;
    try {
      return await _ofertaService.getOfferImageBytes(widget.imagenId!);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _ofertaService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _placeholder(
            context: context,
            child: SizedBox(
              width: AppTheme.scale(context, AppTheme.spacing16),
              height: AppTheme.scale(context, AppTheme.spacing16),
              child: const CircularProgressIndicator(
                strokeWidth: 1.5,
                color: AppTheme.primaryColor,
              ),
            ),
          );
        }

        final bytes = snapshot.data;
        if (bytes != null) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => AppImageViewer.showMemory(context, bytes),
            child: SizedBox(
              width: AppTheme.scale(context, 70),
              height: AppTheme.scale(context, 70),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) =>
                    const SizedBox.shrink(),
              ),
            ),
          );
        }

        final initial = widget.providerName.isNotEmpty
            ? widget.providerName[0].toUpperCase()
            : 'P';
        return _placeholder(
          context: context,
          child: Text(
            initial,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 24),
              fontWeight: FontWeight.w700,
              color: AppTheme.textTertiary,
            ),
          ),
        );
      },
    );
  }

  Widget _placeholder({required BuildContext context, required Widget child}) {
    return Container(
      width: AppTheme.scale(context, 70),
      height: AppTheme.scale(context, 70),
      color: AppTheme.surfaceSubtle,
      child: Center(child: child),
    );
  }
}

// ── Pills ─────────────────────────────────────────────────────────────────────

class _Pill extends StatelessWidget {
  final String label;
  final bool accent;

  const _Pill({required this.label, this.accent = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing7),
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      decoration: BoxDecoration(
        color: accent
            ? AppTheme.successColor.withValues(alpha: 0.08)
            : AppTheme.surfaceSubtle,
        border: Border.all(
          color: accent
              ? AppTheme.successColor.withValues(alpha: 0.25)
              : AppTheme.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w600,
          color: accent ? AppTheme.successColor : AppTheme.overlayStrong,
        ),
      ),
    );
  }
}
