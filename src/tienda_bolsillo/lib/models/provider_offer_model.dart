/// Ítem pedido por el cliente dentro de una solicitud -- lo que el
/// proveedor está cotizando en cada [OfertaItem].
class ProductoSolicitado {
  final String nombre;
  final int cantidadSolicitada;
  final String? descripcion;
  final String? categoria;

  ProductoSolicitado({
    required this.nombre,
    required this.cantidadSolicitada,
    this.descripcion,
    this.categoria,
  });

  factory ProductoSolicitado.fromJson(Map<String, dynamic> json) {
    return ProductoSolicitado(
      nombre: json['nombre'] ?? '',
      cantidadSolicitada: json['cantidad_solicitada'] ?? 0,
      descripcion: json['descripcion'],
      categoria: json['categoria'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'nombre': nombre,
      'cantidad_solicitada': cantidadSolicitada,
      'descripcion': descripcion,
      'categoria': categoria,
    };
  }
}

/// Línea de una oferta del proveedor. [productoSolicitado] es null cuando
/// el proveedor ofrece un producto propio en vez de cotizar uno de los
/// pedidos por el cliente.
class OfertaItem {
  String nombreProducto;
  String descripcionProducto;
  int cantidad;
  double precioUnitario;
  final ProductoSolicitado? productoSolicitado;

  OfertaItem({
    this.nombreProducto = '',
    this.descripcionProducto = '',
    this.cantidad = 0,
    this.precioUnitario = 0.0,
    this.productoSolicitado,
  });

  double get subtotal => cantidad * precioUnitario;

  bool get esValido =>
      nombreProducto.isNotEmpty && cantidad > 0 && precioUnitario > 0;

  Map<String, dynamic> toJson() {
    return {
      'nombre_producto': nombreProducto,
      'descripcion_producto': descripcionProducto.isEmpty
          ? null
          : descripcionProducto,
      'cantidad': cantidad,
      'precio_unitario': precioUnitario,
      'subtotal': subtotal,
      'producto_solicitado': productoSolicitado?.toJson(),
    };
  }
}

/// Oferta que un proveedor arma para una solicitud, con sus líneas
/// ([OfertaItem]) y el total calculado a partir de ellas.
class OfertaModel {
  final int solicitudId;
  final List<OfertaItem> items;
  final List<ProductoSolicitado> productosSolicitados;
  String? rutaFotoEvidencia;
  DateTime fechaCreacion;

  OfertaModel({
    required this.solicitudId,
    List<OfertaItem>? items,
    List<ProductoSolicitado>? productosSolicitados,
    this.rutaFotoEvidencia,
    DateTime? fechaCreacion,
  }) : items = items ?? [],
       productosSolicitados = productosSolicitados ?? [],
       fechaCreacion = fechaCreacion ?? DateTime.now();

  double get totalGeneral {
    return items.fold(0.0, (sum, item) => sum + item.subtotal);
  }

  bool get esValida {
    return totalGeneral > 0 &&
        items.any((item) => item.esValido) &&
        rutaFotoEvidencia != null;
  }

  int get cantidadItemsValidos {
    return items.where((item) => item.esValido).length;
  }

  Map<String, dynamic> toJson() {
    return {
      'solicitud_id': solicitudId,
      'items': items.map((item) => item.toJson()).toList(),
      'productos_solicitados': productosSolicitados
          .map((p) => p.toJson())
          .toList(),
      'total_general': totalGeneral,
      'ruta_foto_evidencia': rutaFotoEvidencia,
      'fecha_creacion': fechaCreacion.toIso8601String(),
    };
  }
}
