import 'dart:typed_data';

/// Validación de los PDF adjuntos.
///
/// Las imágenes salieron de acá: formato, peso y dimensiones las gobierna
/// [ImagePreset] en `lib/utils/image_policy.dart`, que además es espejo de la
/// política del backend. Tener las dos cosas en dos archivos distintos era
/// justamente lo que dejaba al chat rechazando por 375 KB mientras el resto
/// de la app no comprobaba nada.
class DocumentValidationUtils {
  static const int maxPdfSizeMb = 10;
  static const int maxPdfSizeBytes = maxPdfSizeMb * 1024 * 1024;

  /// Valida un PDF (bytes + nombre de archivo).
  /// Retorna null si es válido, o el mensaje de error si no.
  static String? validatePdf(Uint8List bytes, String filename) {
    if (bytes.length > maxPdfSizeBytes) {
      final mb = bytes.length / (1024 * 1024);
      return 'El PDF supera el límite de $maxPdfSizeMb MB (${mb.toStringAsFixed(1)} MB).';
    }

    final ext = filename.split('.').last.toLowerCase();
    if (ext != 'pdf') {
      return 'El archivo no tiene extensión .pdf';
    }

    return null;
  }

  static String formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
