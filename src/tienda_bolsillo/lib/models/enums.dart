enum EstadoOfertaEnum {
  activo('ACTIVO'),

  /// El cliente la eligió y el proveedor todavía no confirma que puede
  /// atender el pedido.
  reservada('RESERVADA'),

  /// Congelada porque otra oferta del mismo pedido está reservada. Si esa
  /// reserva se cae, vuelve a ACTIVO.
  enEspera('EN_ESPERA'),

  /// Confirmada por el proveedor: el cliente ya puede pagar.
  aceptada('ACEPTADA'),
  enProceso('EN_PROCESO'),
  completada('COMPLETADA'),
  cancelada('CANCELADA'),
  inactivo('INACTIVO'),
  rechazada('RECHAZADA');

  final String value;
  const EstadoOfertaEnum(this.value);

  static EstadoOfertaEnum fromString(String value) {
    return EstadoOfertaEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => EstadoOfertaEnum.activo,
    );
  }
}

/// Estados posibles de una Solicitud. Contexto propio: no comparte valores
/// con EstadoOfertaEnum aunque ambos tengan ACTIVO/ACEPTADA/CANCELADA.
enum EstadoSolicitudEnum {
  activo('ACTIVO'),
  aceptada('ACEPTADA'),
  cerrado('CERRADO'),
  cancelada('CANCELADA'),
  expirada('EXPIRADA');

  final String value;
  const EstadoSolicitudEnum(this.value);

  static EstadoSolicitudEnum fromString(String value) {
    return EstadoSolicitudEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => EstadoSolicitudEnum.activo,
    );
  }
}

enum TipoSolicitudEnum {
  producto('PRODUCTO'),
  servicio('SERVICIO'),
  productoYServicio('PRODUCTO_Y_SERVICIO'),
  otro('OTRO');

  final String value;
  const TipoSolicitudEnum(this.value);

  static TipoSolicitudEnum fromString(String value) {
    return TipoSolicitudEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => TipoSolicitudEnum.producto,
    );
  }

  String get label {
    switch (this) {
      case TipoSolicitudEnum.producto:
        return 'PRODUCTO';
      case TipoSolicitudEnum.servicio:
        return 'SERVICIO';
      case TipoSolicitudEnum.productoYServicio:
        return 'PRODUCTO + SERVICIO';
      case TipoSolicitudEnum.otro:
        return 'OTRO';
    }
  }
}

enum TipoEntregaOfertaEnum {
  retiroTienda('RETIRO_TIENDA'),
  envioDomicilio('ENVIO_DOMICILIO');

  final String value;
  const TipoEntregaOfertaEnum(this.value);

  static TipoEntregaOfertaEnum fromString(String value) {
    return TipoEntregaOfertaEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => TipoEntregaOfertaEnum.retiroTienda,
    );
  }
}

enum EstadoClienteEnum {
  activo('ACTIVO'),
  inactivo('INACTIVO');

  final String value;
  const EstadoClienteEnum(this.value);

  static EstadoClienteEnum fromString(String value) {
    return EstadoClienteEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => EstadoClienteEnum.inactivo,
    );
  }
}

enum NivelRegistroClienteEnum {
  n0('N0'),
  n1Pendiente('N1_PENDIENTE'),
  n1Aprobado('N1_APROBADO'),
  n1Rechazado('N1_RECHAZADO');

  final String value;
  const NivelRegistroClienteEnum(this.value);

  static NivelRegistroClienteEnum fromString(String value) {
    return NivelRegistroClienteEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => NivelRegistroClienteEnum.n0,
    );
  }
}

enum EstadoProveedorEnum {
  /// Nivel 0: registro mínimo, sin RUC/cédula/documentos enviados todavía.
  perfilIncompleto('PERFIL_INCOMPLETO'),
  activo('ACTIVO'),
  /// Nivel 1 enviado (RUC/cédula/documentos), en cola de revisión.
  pendiente('PENDIENTE'),
  inactivo('INACTIVO');

  final String value;
  const EstadoProveedorEnum(this.value);

  static EstadoProveedorEnum fromString(String value) {
    return EstadoProveedorEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => EstadoProveedorEnum.pendiente,
    );
  }
}

enum EstadoSolicitudActualizacionEnum {
  pendiente('PENDIENTE'),
  aprobado('APROBADO'),
  rechazado('RECHAZADO');

  final String value;
  const EstadoSolicitudActualizacionEnum(this.value);

  static EstadoSolicitudActualizacionEnum fromString(String value) {
    return EstadoSolicitudActualizacionEnum.values.firstWhere(
      (e) => e.value == value,
      orElse: () => EstadoSolicitudActualizacionEnum.pendiente,
    );
  }
}

enum AspectoCalificacionEnum {
  metodosPago('METODOS_PAGO'),
  metodosEntrega('METODOS_ENTREGA'),
  experienciaGeneral('EXPERIENCIA_GENERAL');

  final String value;
  const AspectoCalificacionEnum(this.value);

  static AspectoCalificacionEnum fromString(String value) {
    return AspectoCalificacionEnum.values.firstWhere(
      (e) => e.value == value.toUpperCase(),
      orElse: () => AspectoCalificacionEnum.experienciaGeneral,
    );
  }
}
