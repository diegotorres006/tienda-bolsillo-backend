import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';

/// Muestra la proforma en PDF de una oferta (Fase 1 / HU-1, Paso 5): el
/// cliente ya veía el pill "Con proforma" pero no podía abrirla. Se
/// descarga a un archivo temporal y se renderiza embebido -- url_launcher
/// con un file:// crashea en Android moderno sin FileProvider.
class ProformaViewerScreen extends StatefulWidget {
  final int offerId;

  const ProformaViewerScreen({super.key, required this.offerId});

  @override
  State<ProformaViewerScreen> createState() => _ProformaViewerScreenState();
}

class _ProformaViewerScreenState extends State<ProformaViewerScreen> {
  late final OfertaService _service;
  Future<String>? _pathFuture;

  @override
  void initState() {
    super.initState();
    _service = OfertaService();
    _pathFuture = _descargarYGuardar();
  }

  Future<String> _descargarYGuardar() async {
    final bytes = await _service.getOfferProformaBytes(widget.offerId);
    final dir = await Directory.systemTemp.createTemp('proforma_');
    final file = File('${dir.path}/proforma_${widget.offerId}.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _descargar() async {
    if (_pathFuture == null) return;
    try {
      final path = await _pathFuture!;
      final bytes = await File(path).readAsBytes();
      if (!mounted) return;
      final outputPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar proforma',
        fileName: 'proforma_${widget.offerId}.pdf',
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        bytes: bytes,
      );
      if (!mounted || outputPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Proforma guardada en tu teléfono')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo descargar la proforma')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Proforma'),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.download),
            tooltip: 'Descargar',
            onPressed: _descargar,
          ),
        ],
      ),
      body: FutureBuilder<String>(
        future: _pathFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing24),
                ),
                child: Text(
                  'No se pudo cargar la proforma. Intenta de nuevo.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.errorColor),
                ),
              ),
            );
          }

          return PDFView(
            filePath: snapshot.data!,
            enableSwipe: true,
            swipeHorizontal: false,
            autoSpacing: true,
            pageFling: true,
          );
        },
      ),
    );
  }
}
