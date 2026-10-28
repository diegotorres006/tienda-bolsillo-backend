import 'dart:typed_data';

enum DocumentSource { pdf, photoCamera, photoGallery }

class DocumentAttachment {
  final Uint8List bytes;
  final String filename;
  final String mimeType;
  final DocumentSource source;

  const DocumentAttachment({
    required this.bytes,
    required this.filename,
    required this.mimeType,
    required this.source,
  });

  bool get isPdf => mimeType == 'application/pdf';

  bool get isImage => mimeType.startsWith('image/');

  int get sizeBytes => bytes.length;

  double get sizeMb => sizeBytes / (1024 * 1024);
}
