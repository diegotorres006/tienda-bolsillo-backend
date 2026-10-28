import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';

/// Evidencia que el proveedor adjuntó a la oferta (fotos, proforma en PDF o
/// descripción libre). La lista liviana de "pedidos por pagar" no la trae
/// (evita N+1, ver `desglose_oferta_sheet.dart`), así que se pide bajo
/// demanda por [ofertaId] -- mismo criterio que `VerDesgloseChip`.
Future<void> showVerOfertaSheet(BuildContext context, {required int ofertaId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _VerOfertaSheet(ofertaId: ofertaId),
  );
}

/// Chip "Ver oferta" que abre [showVerOfertaSheet] al tocarlo -- para que el
/// cliente pueda revisar la evidencia que aceptó justo antes de pagarla.
class VerOfertaChip extends StatelessWidget {
  final int ofertaId;

  const VerOfertaChip({super.key, required this.ofertaId});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => showVerOfertaSheet(context, ofertaId: ofertaId),
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing10),
          vertical: AppTheme.scale(context, AppTheme.spacing4),
        ),
        decoration: BoxDecoration(
          color: AppTheme.primaryColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: Border.all(
            color: AppTheme.primaryColor.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.eye,
              size: AppTheme.icon14,
              color: AppTheme.primaryColor,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
            Text(
              'Ver oferta',
              style: AppTheme.caption.copyWith(
                color: AppTheme.primaryColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerOfertaSheet extends StatefulWidget {
  final int ofertaId;

  const _VerOfertaSheet({required this.ofertaId});

  @override
  State<_VerOfertaSheet> createState() => _VerOfertaSheetState();
}

class _VerOfertaSheetState extends State<_VerOfertaSheet> {
  final _service = OfertaService();
  late final Future<OfertaResponse> _future;

  @override
  void initState() {
    super.initState();
    _future = _service.getOfferById(widget.ofertaId);
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing16),
              vertical: AppTheme.scale(context, AppTheme.spacing12),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.eye, color: AppTheme.primaryColor),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                Expanded(
                  child: Text(
                    'Detalle de la oferta',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 16),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.border),
          Expanded(
            child: FutureBuilder<OfertaResponse>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                  );
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(
                        AppTheme.scale(context, AppTheme.spacing16),
                      ),
                      child: Text(
                        'No se pudo cargar la oferta. Intenta de nuevo.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.errorColor),
                      ),
                    ),
                  );
                }
                return _EvidenciaOferta(
                  oferta: snapshot.data!,
                  service: _service,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Mismo criterio que `_OfertaBg` en `oferta_pendiente_card.dart`: fotos si
/// hay, si no proforma en PDF, si no la descripción libre -- el flujo de
/// creación de la oferta trata a las tres como excluyentes entre sí.
class _EvidenciaOferta extends StatefulWidget {
  final OfertaResponse oferta;
  final OfertaService service;

  const _EvidenciaOferta({required this.oferta, required this.service});

  @override
  State<_EvidenciaOferta> createState() => _EvidenciaOfertaState();
}

class _EvidenciaOfertaState extends State<_EvidenciaOferta> {
  late final Future<String>? _pdfPathFuture;

  List<String> get _fotos {
    final oferta = widget.oferta;
    if (oferta.imagenesIds.isNotEmpty) return oferta.imagenesIds;
    return oferta.imagenId != null ? [oferta.imagenId!] : const [];
  }

  bool get _mostrarPdf => _fotos.isEmpty && widget.oferta.tieneProforma;

  @override
  void initState() {
    super.initState();
    _pdfPathFuture = _mostrarPdf ? _loadPdf() : null;
  }

  Future<String> _loadPdf() async {
    final bytes = await widget.service.getOfferProformaBytes(widget.oferta.id);
    final dir = await Directory.systemTemp.createTemp('proforma_sheet_');
    final file = File('${dir.path}/proforma_${widget.oferta.id}.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Widget build(BuildContext context) {
    final fotos = _fotos;
    if (fotos.isNotEmpty) {
      return ImageCarousel(
        imagenIds: fotos,
        fetch: widget.service.getOfferImageBytes,
      );
    }

    if (_mostrarPdf) {
      return FutureBuilder<String>(
        future: _pdfPathFuture,
        builder: (_, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }
          return PDFView(
            filePath: snapshot.data!,
            enableSwipe: true,
            swipeHorizontal: false,
            autoSpacing: true,
            pageFling: true,
            fitPolicy: FitPolicy.BOTH,
          );
        },
      );
    }

    final descripcion = widget.oferta.descripcionEvidencia;
    if (descripcion != null && descripcion.trim().isNotEmpty) {
      return Container(
        color: AppTheme.black,
        alignment: Alignment.center,
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: SingleChildScrollView(
          child: Text(
            descripcion,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppTheme.white,
              fontWeight: FontWeight.w800,
              fontSize: AppTheme.scaleText(context, 20),
              height: 1.4,
            ),
          ),
        ),
      );
    }

    return Center(
      child: Text(
        'Esta oferta no tiene evidencia adjunta.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppTheme.textSecondary),
      ),
    );
  }
}
