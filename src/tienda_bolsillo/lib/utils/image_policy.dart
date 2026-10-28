/// Espejo de `app/utils/imagen_policy.py`. Los dos archivos tienen que
/// moverse en el mismo despliegue: acá se comprime contra [objetivoKb] y allá
/// se rechaza por encima de [maximoKb], así que bajar uno solo de los dos
/// hace que la app suba fotos que el servidor devuelve.
///
/// Los números no son iguales entre presets a propósito: un avatar y una
/// cédula no tienen por qué pesar lo mismo. Lo que se unifica es el método
/// (redimensionar con el picker, después ajustar calidad hasta caber en el
/// presupuesto) y el hecho de que exista un techo.
class ImagePreset {
  /// Lado mayor en píxeles. Lo aplica el picker al seleccionar.
  final int ladoMayorPx;

  /// Alto máximo, para los presets cuyo espacio no es cuadrado. Cuando es
  /// null la foto entra en un cuadrado de [ladoMayorPx] de lado.
  final int? altoMaxPx;

  /// Peso al que apunta la compresión.
  final int objetivoKb;

  /// Peso que el backend ya rechaza. La franja contra [objetivoKb] absorbe
  /// que la compresión no acierte al byte exacto.
  final int maximoKb;

  const ImagePreset._({
    required this.ladoMayorPx,
    required this.objetivoKb,
    required this.maximoKb,
    this.altoMaxPx,
  });

  /// Foto de perfil de cliente y proveedor.
  static const avatar = ImagePreset._(
    ladoMayorPx: 600,
    objetivoKb: 80,
    maximoKb: 150,
  );

  /// Fotos de pedido, de oferta y de chat: lo que una persona mira para
  /// entender qué producto es.
  static const catalogo = ImagePreset._(
    ladoMayorPx: 1600,
    objetivoKb: 300,
    maximoKb: 400,
  );

  /// Comprobante de pago. Más resolución que catálogo porque hay que poder
  /// leer un número de referencia impreso chico.
  static const comprobante = ImagePreset._(
    ladoMayorPx: 2048,
    objetivoKb: 400,
    maximoKb: 550,
  );

  /// Documentos de identidad: el techo más alto, porque de esto depende que
  /// mesa de ayuda pueda validar una cédula.
  static const documento = ImagePreset._(
    ladoMayorPx: 2048,
    objetivoKb: 500,
    maximoKb: 800,
  );

  /// Banners de publicidad: el único slot apaisado, de ahí el alto acotado
  /// aparte.
  static const banner = ImagePreset._(
    ladoMayorPx: 1600,
    altoMaxPx: 900,
    objetivoKb: 300,
    maximoKb: 400,
  );

  int get objetivoBytes => objetivoKb * 1024;
  int get maximoBytes => maximoKb * 1024;
  int get altoEfectivoPx => altoMaxPx ?? ladoMayorPx;
}

/// Piso de calidad: una foto más chica que esto no deja ver qué producto es.
/// Se comprueba acá y no en el servidor porque es acá donde la imagen ya está
/// decodificada y el usuario puede elegir otra; el backend solo mira el peso,
/// que por sí solo no distingue una miniatura de una pared lisa bien
/// comprimida.
const int kImagenMinimoLadoPx = 200;
