/// Metadatos de un banner; la imagen se pide aparte en binario para no
/// bajar todos los banners al pintar uno solo.
class BannerModel {
  final String id;
  final String mimeType;
  final String? titulo;
  final int orden;
  final bool activo;

  const BannerModel({
    required this.id,
    required this.mimeType,
    this.titulo,
    required this.orden,
    this.activo = true,
  });

  factory BannerModel.fromJson(Map<String, dynamic> json) {
    final orden = json['orden'];
    return BannerModel(
      id: json['id']?.toString() ?? '',
      mimeType: json['mime_type'] as String? ?? 'image/jpeg',
      titulo: json['titulo'] as String?,
      orden: orden is int ? orden : int.tryParse(orden?.toString() ?? '') ?? 0,
      activo:
          json['activo'] as bool? ??
          json['habilitado'] as bool? ??
          json['is_active'] as bool? ??
          true,
    );
  }
}
