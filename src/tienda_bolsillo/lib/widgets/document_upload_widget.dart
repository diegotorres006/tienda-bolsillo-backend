import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/service/image_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/document_attachment.dart';
import 'package:tienda_bolsillo/utils/document_validation_utils.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _DocumentMode { unselected, pdf, photo }

enum _AddDocumentAction { camera, gallery, pdf }

class DocumentUploadWidget extends StatefulWidget {
  final String label;
  final String description;
  final List<DocumentAttachment> attachments;
  final void Function(List<DocumentAttachment>) onChanged;
  final int photoMinCount;
  final int photoMaxCount;
  final List<String>? slotLabels;

  final IconData emptyIcon;
  // Ilustración SVG mostrada en los slots vacíos en vez de [emptyIcon] --

  final String? emptyIconAsset;
  final bool allowPdf;

  const DocumentUploadWidget({
    super.key,
    required this.label,
    this.description = '',
    required this.attachments,
    required this.onChanged,
    required this.photoMinCount,
    required this.photoMaxCount,
    this.slotLabels,
    this.emptyIcon = LucideIcons.imagePlus,
    this.emptyIconAsset,
    this.allowPdf = true,
  });

  @override
  State<DocumentUploadWidget> createState() => _DocumentUploadWidgetState();
}

class _DocumentUploadWidgetState extends State<DocumentUploadWidget> {
  _DocumentMode _mode = _DocumentMode.unselected;

  @override
  void initState() {
    super.initState();
    if (widget.attachments.isNotEmpty) {
      _mode = widget.attachments.first.isPdf
          ? _DocumentMode.pdf
          : _DocumentMode.photo;
    } else if (!widget.allowPdf) {
      _mode = _DocumentMode.photo;
    }
  }

  void _reset() {
    widget.onChanged([]);
    setState(
      () => _mode = widget.allowPdf
          ? _DocumentMode.unselected
          : _DocumentMode.photo,
    );
  }

  String _slotLabel(int i) =>
      (widget.slotLabels != null && i < widget.slotLabels!.length)
      ? widget.slotLabels![i]
      : 'Foto ${i + 1}';

  bool _isSlotRequired(int i) => i < widget.photoMinCount;

  Future<void> _pickPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      _showError('No se pudo leer el PDF.');
      return;
    }
    final error = DocumentValidationUtils.validatePdf(bytes, file.name);
    if (error != null) {
      _showError(error);
      return;
    }
    setState(() => _mode = _DocumentMode.pdf);
    widget.onChanged([
      DocumentAttachment(
        bytes: bytes,
        filename: file.name,
        mimeType: 'application/pdf',
        source: DocumentSource.pdf,
      ),
    ]);
  }

  Future<void> _pickPhoto(int slot, ImageSource source) async {
    final CompressedImage? foto;
    try {
      foto = await ImageCompressionService.pickOne(
        source: source,
        preset: ImagePreset.documento,
      );
    } on ImageException catch (e) {
      _showError(e.message);
      return;
    }
    if (foto == null) return;

    // La compresión siempre entrega JPEG, incluso si el origen era HEIC.
    final attachment = DocumentAttachment(
      bytes: foto.bytes,
      filename: foto.filename,
      mimeType: 'image/jpeg',
      source: source == ImageSource.camera
          ? DocumentSource.photoCamera
          : DocumentSource.photoGallery,
    );
    final updated = List<DocumentAttachment>.from(widget.attachments);
    if (slot < updated.length) {
      updated[slot] = attachment;
    } else {
      updated.add(attachment);
    }
    setState(() => _mode = _DocumentMode.photo);
    widget.onChanged(updated);
  }

  void _removePhoto(int i) {
    final updated = List<DocumentAttachment>.from(widget.attachments)
      ..removeAt(i);
    widget.onChanged(updated);
    if (updated.isEmpty && widget.allowPdf) {
      setState(() => _mode = _DocumentMode.unselected);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    AppDialog.blocked(context, title: 'Error de archivo', message: msg);
  }

  Future<void> _showSourceSheet(int slot) async {
    final source = await showImageSourceSheet(context, title: _slotLabel(slot));
    if (source != null) _pickPhoto(slot, source);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label.isNotEmpty) ...[
          _buildHeader(),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        ],
        if (_mode == _DocumentMode.unselected) _buildModeSelector(),
        if (_mode == _DocumentMode.pdf) _buildPdfSection(),
        if (_mode == _DocumentMode.photo) _buildPhotoSection(),
        if (widget.allowPdf && _mode != _DocumentMode.unselected)
          _buildChangeMode(),
      ],
    );
  }

  Widget _buildHeader() {
    return Text(
      widget.label,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: AppTheme.scaleText(context, 13),
        color: AppTheme.textPrimary,
      ),
    );
  }

  // ── Sin seleccionar: un solo botón que abre una hoja de opciones ─────────

  Widget _buildModeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.description.isNotEmpty) ...[
          Text(
            widget.description,
            style: TextStyle(
              color: AppTheme.textSecondary,
              fontSize: AppTheme.scaleText(context, 12),
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _showAddDocumentSheet,
                icon: Icon(
                  LucideIcons.plus,
                  size: AppTheme.icon18,
                  color: AppTheme.primaryColor,
                ),
                label: const Text('Agregar documento'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.textPrimary,
                  side: BorderSide(color: AppTheme.border),
                  padding: EdgeInsets.symmetric(
                    vertical: AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radius6),
                  ),
                  backgroundColor: AppTheme.white,
                ),
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),

            Tooltip(
              triggerMode: TooltipTriggerMode.tap,
              message:
                  'Máx. ${ApiConfig.signupPdfMaxSizeMb} MB PDF · '
                  '${ApiConfig.signupImageMaxSizeMb} MB imagen',
              textStyle: TextStyle(
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 12),
              ),
              decoration: BoxDecoration(
                color: AppTheme.textPrimary,
                borderRadius: BorderRadius.circular(AppTheme.radius6),
              ),
              child: Icon(
                LucideIcons.circleHelp,
                size: AppTheme.icon20,
                color: AppTheme.textTertiary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showAddDocumentSheet() async {
    final action = await showModalBottomSheet<_AddDocumentAction>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: AppTheme.scale(context, AppTheme.spacing12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetDragHandle(),
              if (widget.label.isNotEmpty) ...[
                Text(
                  widget.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: AppTheme.scaleText(context, 15),
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
              ],
              _AddDocumentTile(
                icon: LucideIcons.camera,
                label: 'Tomar foto',
                onTap: () => Navigator.pop(context, _AddDocumentAction.camera),
              ),
              _AddDocumentTile(
                icon: LucideIcons.images,
                label: 'Elegir de galería',
                onTap: () => Navigator.pop(context, _AddDocumentAction.gallery),
              ),
              _AddDocumentTile(
                icon: LucideIcons.fileText,
                label: 'Subir PDF',
                onTap: () => Navigator.pop(context, _AddDocumentAction.pdf),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _AddDocumentAction.camera:
        await _pickPhoto(0, ImageSource.camera);
      case _AddDocumentAction.gallery:
        await _pickPhoto(0, ImageSource.gallery);
      case _AddDocumentAction.pdf:
        await _pickPdf();
    }
  }

  Widget _buildPdfSection() {
    final pdf = widget.attachments.isNotEmpty ? widget.attachments.first : null;
    if (pdf == null) {
      return OutlinedButton(
        onPressed: _pickPdf,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.textPrimary,
          side: BorderSide(color: AppTheme.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radius6),
          ),
        ),
        child: const Text('Seleccionar PDF'),
      );
    }
    return Row(
      children: [
        Icon(
          LucideIcons.fileText,
          color: AppTheme.textSecondary,
          size: AppTheme.scale(context, 22),
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pdf.filename,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 13),
                  fontWeight: FontWeight.w500,
                  color: AppTheme.primaryColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                DocumentValidationUtils.formatSize(pdf.sizeBytes),
                style: TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: AppTheme.scaleText(context, 12),
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _reset,
          icon: const Icon(LucideIcons.x, size: AppTheme.icon18),
          color: AppTheme.textTertiary,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  // ── Fotos: apiladas verticalmente (1-3) o en grid 2 columnas (4+) ─────────

  Widget _buildSlot(int i) {
    final hasPhoto = i < widget.attachments.length;
    return _PhotoSlot(
      label: _slotLabel(i),
      isRequired: _isSlotRequired(i),
      emptyIcon: widget.emptyIcon,
      emptyIconAsset: widget.emptyIconAsset,
      attachment: hasPhoto ? widget.attachments[i] : null,
      onTap: () => _showSourceSheet(i),
      onRemove: hasPhoto ? () => _removePhoto(i) : null,
      onViewFullscreen: hasPhoto
          ? () =>
                AppImageViewer.showMemory(context, widget.attachments[i].bytes)
          : null,
    );
  }

  Widget _buildPhotoSection() {
    if (widget.photoMaxCount >= 4) return _buildPhotoGrid();

    return Column(
      children: List.generate(widget.photoMaxCount, (i) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: AppTheme.scale(context, AppTheme.spacing10),
          ),
          child: _buildSlot(i),
        );
      }),
    );
  }

  Widget _buildPhotoGrid() {
    final rows = <Widget>[];
    for (var i = 0; i < widget.photoMaxCount; i += 2) {
      final hasSecond = i + 1 < widget.photoMaxCount;
      rows.add(
        Padding(
          padding: EdgeInsets.only(
            bottom: AppTheme.scale(context, AppTheme.spacing10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildSlot(i)),
              if (hasSecond) ...[
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
                Expanded(child: _buildSlot(i + 1)),
              ],
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _buildChangeMode() {
    return Padding(
      padding: EdgeInsets.only(
        top: AppTheme.scale(context, AppTheme.spacing4),
        bottom: AppTheme.scale(context, AppTheme.spacing2),
      ),
      child: GestureDetector(
        onTap: _reset,
        child: Text(
          'Cambiar modo',
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 12),
            color: AppTheme.textTertiary,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
  }
}

class _AddDocumentTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _AddDocumentTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: AppTheme.scale(context, 40),
        height: AppTheme.scale(context, 40),
        decoration: BoxDecoration(
          color: AppTheme.primaryColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(AppTheme.radius8),
        ),
        child: Icon(icon, color: AppTheme.primaryColor),
      ),
      title: Text(
        label,
        style: TextStyle(fontSize: AppTheme.scaleText(context, 14)),
      ),
    );
  }
}

class _PhotoSlot extends StatelessWidget {
  final String label;
  final bool isRequired;
  final IconData emptyIcon;
  final String? emptyIconAsset;
  final DocumentAttachment? attachment;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final VoidCallback? onViewFullscreen;

  const _PhotoSlot({
    required this.label,
    required this.isRequired,
    required this.emptyIcon,
    this.emptyIconAsset,
    required this.attachment,
    required this.onTap,
    this.onRemove,
    this.onViewFullscreen,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: AppTheme.scaleText(context, 13),
              ),
            ),
            if (isRequired) ...[
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing3)),
              Text(
                '*',
                style: TextStyle(
                  color: AppTheme.primaryColor,
                  fontSize: AppTheme.scaleText(context, 13),
                ),
              ),
            ] else ...[
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
            ],
          ],
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
        attachment != null ? _buildPreview(context) : _buildEmpty(context),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final hasIllustration = emptyIconAsset != null;
    final isRaster =
        (emptyIconAsset?.endsWith('.png') ?? false) ||
        (emptyIconAsset?.endsWith('.jpg') ?? false) ||
        (emptyIconAsset?.endsWith('.jpeg') ?? false);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: AppTheme.scale(context, hasIllustration ? 130 : 100),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.border),
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          color: AppTheme.white,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasIllustration && isRaster)
                Image.asset(
                  emptyIconAsset!,
                  width: AppTheme.scale(context, 100),
                  height: AppTheme.scale(context, 96),
                  fit: BoxFit.contain,
                )
              else if (hasIllustration)
                SvgPicture.asset(
                  emptyIconAsset!,
                  width: AppTheme.scale(context, 88),
                  height: AppTheme.scale(context, 88),
                )
              else
                Icon(
                  emptyIcon,
                  size: AppTheme.icon28,
                  color: AppTheme.textTertiary,
                ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                'Toca para agregar',
                style: TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: AppTheme.scaleText(context, 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          child: SizedBox(
            height: AppTheme.scale(context, 120),
            width: double.infinity,
            child: Image.memory(
              attachment!.bytes,
              fit: BoxFit.cover,
              errorBuilder: (ctx, err, st) => const Center(
                child: Icon(
                  LucideIcons.imageOff,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ),
        ),
        if (onViewFullscreen != null)
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing6),
            left: AppTheme.scale(context, AppTheme.spacing6),
            child: GestureDetector(
              onTap: onViewFullscreen,
              child: Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing5),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(AppTheme.radius5),
                ),
                child: const Icon(
                  LucideIcons.fullscreen,
                  color: AppTheme.white,
                  size: AppTheme.icon18,
                ),
              ),
            ),
          ),
        if (onRemove != null)
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing6),
            right: AppTheme.scale(context, AppTheme.spacing6),
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing5),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(AppTheme.radius5),
                ),
                child: const Icon(
                  LucideIcons.x,
                  color: AppTheme.white,
                  size: AppTheme.icon16,
                ),
              ),
            ),
          ),
        Positioned(
          bottom: AppTheme.scale(context, AppTheme.spacing6),
          right: AppTheme.scale(context, AppTheme.spacing6),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing6),
              vertical: AppTheme.scale(context, AppTheme.spacing2),
            ),
            decoration: BoxDecoration(
              color: AppTheme.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AppTheme.radius4),
            ),
            child: Text(
              DocumentValidationUtils.formatSize(attachment!.sizeBytes),
              style: TextStyle(
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
