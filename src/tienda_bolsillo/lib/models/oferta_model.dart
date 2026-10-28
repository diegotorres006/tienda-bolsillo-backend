library;

class SolicitudCliente {
  final String nombreCliente;
  final List<ProductoSolicitado> productosSolicitados;

  SolicitudCliente({
    required this.nombreCliente,
    required this.productosSolicitados,
  });
}

class ProductoSolicitado {
  final String nombre;
  final int? cantidad;

  ProductoSolicitado({required this.nombre, this.cantidad});
}

class ProductoOferta {
  String nombre;
  String? descripcion;
  double precioUnitario;
  int? cantidad;

  ProductoOferta({
    required this.nombre,
    this.descripcion,
    required this.precioUnitario,
    this.cantidad,
  });

  double get total => (cantidad ?? 1) * precioUnitario;
}

class Oferta {
  final List<ProductoOferta> productos;
  final String? mensajeAdicional;
  final LogisticaOfertaDraft logistica;

  Oferta({
    required this.productos,
    this.mensajeAdicional,
    this.logistica = const LogisticaOfertaDraft(),
  });

  double get subtotalProductos => productos.fold(0, (sum, p) => sum + p.total);
  double get totalRetiro => subtotalProductos;
  double get totalDomicilio =>
      subtotalProductos + logistica.costoEnvioDomicilio;
}

class LogisticaOfertaDraft {
  final bool ofreceRetiroTienda;
  final bool ofreceEnvioDomicilio;
  final int tiempoEnvioDomicilioMinutos;
  final double costoEnvioDomicilio;

  const LogisticaOfertaDraft({
    this.ofreceRetiroTienda = true,
    this.ofreceEnvioDomicilio = false,
    this.tiempoEnvioDomicilioMinutos = 0,
    this.costoEnvioDomicilio = 0,
  });

  LogisticaOfertaDraft copyWith({
    bool? ofreceRetiroTienda,
    bool? ofreceEnvioDomicilio,
    int? tiempoEnvioDomicilioMinutos,
    double? costoEnvioDomicilio,
  }) {
    return LogisticaOfertaDraft(
      ofreceRetiroTienda: ofreceRetiroTienda ?? this.ofreceRetiroTienda,
      ofreceEnvioDomicilio: ofreceEnvioDomicilio ?? this.ofreceEnvioDomicilio,
      tiempoEnvioDomicilioMinutos:
          tiempoEnvioDomicilioMinutos ?? this.tiempoEnvioDomicilioMinutos,
      costoEnvioDomicilio: costoEnvioDomicilio ?? this.costoEnvioDomicilio,
    );
  }
}
