import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tienda_bolsillo/service/image_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';

/// Una foto ya comprimida en los tres formatos que consume la app: bytes,
/// `File` y base64.
class CompressedImage {
  final Uint8List bytes;
  final File file;
  final String filename;

  CompressedImage({
    required this.bytes,
    required this.file,
    required this.filename,
  });

  /// Se calcula una sola vez: codificar 300 KB en cada `build` sería caro.
  late final String base64 = base64Encode(bytes);

  int get sizeBytes => bytes.length;
}

class PickedImages {
  final List<CompressedImage> images;

  /// Elegidas por el usuario pero recortadas por el máximo permitido.
  final int omitidas;

  /// Elegidas pero imposibles de procesar (formato ilegible, archivo roto).
  final int fallidas;

  const PickedImages({
    required this.images,
    this.omitidas = 0,
    this.fallidas = 0,
  });
}

/// Selección y compresión de fotos contra el presupuesto de un [ImagePreset].
/// El picker se ocupa solo de la geometría; la compresión itera hasta
/// caber en el presupuesto de bytes (calidad fija no lo garantiza).
class ImageCompressionService {
  static const _calidadInicial = 85;
  static const _calidadMinima = 50;
  static const _pasoCalidad = 5;

  /// Cuando ni la calidad mínima alcanza, se reduce la resolución y se
  /// repite el barrido. Tres pasos llevan una foto a la mitad de su lado.
  static const _factorReduccion = 0.8;
  static const _reduccionesMax = 3;

  static final ImagePicker _picker = ImagePicker();

  /// Toma una foto de cámara o galería (`null` si cancela). Lanza
  /// [ImageException] si no sirve o no cupo en el presupuesto.
  static Future<CompressedImage?> pickOne({
    required ImageSource source,
    required ImagePreset preset,
  }) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: preset.ladoMayorPx.toDouble(),
      maxHeight: preset.altoEfectivoPx.toDouble(),
    );
    if (picked == null) return null;
    return compress(picked, preset);
  }

  /// Selección múltiple de galería, recortada a [maximo] si se pasa. A
  /// diferencia de [pickOne], las fotos que fallan no abortan la tanda.
  static Future<PickedImages> pickMultiple({
    required ImagePreset preset,
    int? maximo,
  }) async {
    final picked = await _picker.pickMultiImage(
      maxWidth: preset.ladoMayorPx.toDouble(),
      maxHeight: preset.altoEfectivoPx.toDouble(),
    );
    if (picked.isEmpty) return const PickedImages(images: []);

    final aceptadas = maximo != null && picked.length > maximo
        ? picked.sublist(0, maximo)
        : picked;

    final resultado = <CompressedImage>[];
    var fallidas = 0;
    for (final archivo in aceptadas) {
      try {
        resultado.add(await compress(archivo, preset));
      } on ImageException {
        fallidas++;
      }
    }

    return PickedImages(
      images: resultado,
      omitidas: picked.length - aceptadas.length,
      fallidas: fallidas,
    );
  }

  /// Comprime una imagen ya elegida hasta caber en el presupuesto del preset.
  static Future<CompressedImage> compress(
    XFile origen,
    ImagePreset preset,
  ) async {
    final original = await origen.readAsBytes();
    final dimensiones = await _dimensiones(original);

    if (dimensiones != null &&
        (dimensiones.$1 < kImagenMinimoLadoPx ||
            dimensiones.$2 < kImagenMinimoLadoPx)) {
      throw ImageException(
        'Esa foto es demasiado pequeña para que se distinga el producto. '
        'Elige otra.',
      );
    }

    // Sin dimensiones no se puede escalar, pero sí ajustar calidad: se deja
    // que el barrido corra igual en vez de rechazar una foto que quizá entra.
    var ancho = dimensiones?.$1 ?? 0;
    var alto = dimensiones?.$2 ?? 0;

    Uint8List mejor = original;

    for (var reduccion = 0; reduccion <= _reduccionesMax; reduccion++) {
      for (
        var calidad = _calidadInicial;
        calidad >= _calidadMinima;
        calidad -= _pasoCalidad
      ) {
        // Siempre desde el original: recomprimir lo ya comprimido acumula
        // pérdida sin ahorrar bytes.
        final salida = await FlutterImageCompress.compressWithList(
          original,
          minWidth: ancho > 0 ? ancho : preset.ladoMayorPx,
          minHeight: alto > 0 ? alto : preset.ladoMayorPx,
          quality: calidad,
          format: CompressFormat.jpeg,
        );

        if (salida.length < mejor.length) mejor = salida;
        if (salida.length <= preset.objetivoBytes) {
          return _materializar(salida, origen);
        }
      }

      if (ancho == 0 || alto == 0) break;

      final siguienteAncho = (ancho * _factorReduccion).round();
      final siguienteAlto = (alto * _factorReduccion).round();
      if (siguienteAncho < kImagenMinimoLadoPx ||
          siguienteAlto < kImagenMinimoLadoPx) {
        break;
      }
      ancho = siguienteAncho;
      alto = siguienteAlto;
    }

    // No llegó al objetivo, pero la franja hasta el máximo existe justo para
    // esto: el servidor la va a aceptar igual.
    if (mejor.length <= preset.maximoBytes) {
      return _materializar(mejor, origen);
    }

    throw ImageException(
      'No pudimos reducir el peso de esa foto lo suficiente. Elige otra.',
    );
  }

  /// Ancho y alto de la imagen, o `null` si el dispositivo no puede
  /// decodificarla (HEIC en algunos Android) -- no es motivo para rechazarla.
  static Future<(int, int)?> _dimensiones(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final medidas = (frame.image.width, frame.image.height);
      frame.image.dispose();
      codec.dispose();
      return medidas;
    } catch (_) {
      return null;
    }
  }

  static Future<CompressedImage> _materializar(
    Uint8List bytes,
    XFile origen,
  ) async {
    final nombre = '${_nombreBase(origen.name)}.jpg';
    final directorio = await Directory.systemTemp.createTemp('tb_img_');
    final archivo = File('${directorio.path}/$nombre');
    await archivo.writeAsBytes(bytes, flush: true);

    return CompressedImage(bytes: bytes, file: archivo, filename: nombre);
  }

  /// La salida siempre es JPEG, así que el nombre pierde su extensión
  /// original -- un `.heic` que ya no es HEIC confundiría al backend.
  static String _nombreBase(String nombreOriginal) {
    final sinRuta = nombreOriginal.split(Platform.pathSeparator).last;
    final punto = sinRuta.lastIndexOf('.');
    final base = punto > 0 ? sinRuta.substring(0, punto) : sinRuta;
    return base.isEmpty ? 'foto' : base;
  }
}
