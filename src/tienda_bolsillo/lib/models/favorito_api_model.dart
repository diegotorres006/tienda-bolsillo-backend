class FavoritoTransaccionCreateRequest {
  final int transaccionId;

  FavoritoTransaccionCreateRequest({required this.transaccionId});

  Map<String, dynamic> toJson() => {'transaccion_id': transaccionId};
}

class FavoritoApiModel {
  final int clienteId;
  final int proveedorId;
  final DateTime createdAt;

  FavoritoApiModel({
    required this.clienteId,
    required this.proveedorId,
    required this.createdAt,
  });

  factory FavoritoApiModel.fromJson(Map<String, dynamic> json) {
    return FavoritoApiModel(
      clienteId: json['cliente_id'] as int,
      proveedorId: json['proveedor_id'] as int,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
