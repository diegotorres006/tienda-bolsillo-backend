class Store {
  final int id;
  final int proveedorId;
  final int? matrizId;
  final String tipoLocal;
  final String codigoLocal;
  final String? nombreLocal;
  final bool activoRecibirSolicitudes;

  Store({
    required this.id,
    required this.proveedorId,
    this.matrizId,
    required this.tipoLocal,
    required this.codigoLocal,
    this.nombreLocal,
    required this.activoRecibirSolicitudes,
  });

  factory Store.fromJson(Map<String, dynamic> json) {
    return Store(
      id: json['id'] as int,
      proveedorId: json['proveedor_id'] as int,
      matrizId: json['matriz_id'] as int?,
      tipoLocal: json['tipo_local'] as String,
      codigoLocal: json['codigo_local'] as String,
      nombreLocal: json['nombre_local'] as String?,
      activoRecibirSolicitudes: json['activo_recibir_solicitudes'] as bool,
    );
  }

  String get nombreMostrado => nombreLocal ?? codigoLocal;
}

class StoreMemberInvitation {
  final int id;
  final int localId;
  final String email;
  final DateTime expiresAt;

  StoreMemberInvitation({
    required this.id,
    required this.localId,
    required this.email,
    required this.expiresAt,
  });

  factory StoreMemberInvitation.fromJson(Map<String, dynamic> json) {
    return StoreMemberInvitation(
      id: json['id'] as int,
      localId: json['local_id'] as int,
      email: json['email'] as String,
      expiresAt: DateTime.parse(json['expires_at'] as String),
    );
  }

  bool get expirada => DateTime.now().isAfter(expiresAt);
}

class StoreMember {
  final int usuarioId;
  final int localId;
  final String email;
  final bool activo;

  StoreMember({
    required this.usuarioId,
    required this.localId,
    required this.email,
    required this.activo,
  });

  factory StoreMember.fromJson(Map<String, dynamic> json) {
    return StoreMember(
      usuarioId: json['usuario_id'] as int,
      localId: json['local_id'] as int,
      email: json['email'] as String,
      activo: json['activo'] as bool,
    );
  }
}

class StoreMemberStatus {
  final int localId;
  final StoreMember? miembro;
  final StoreMemberInvitation? invitacion;

  StoreMemberStatus({required this.localId, this.miembro, this.invitacion});

  factory StoreMemberStatus.fromJson(Map<String, dynamic> json) {
    return StoreMemberStatus(
      localId: json['local_id'] as int,
      miembro: json['miembro'] == null
          ? null
          : StoreMember.fromJson(json['miembro'] as Map<String, dynamic>),
      invitacion: json['invitacion'] == null
          ? null
          : StoreMemberInvitation.fromJson(
              json['invitacion'] as Map<String, dynamic>,
            ),
    );
  }
}

class StoreMemberResetPasswordResult {
  final String code;
  final DateTime expiresAt;

  StoreMemberResetPasswordResult({required this.code, required this.expiresAt});

  factory StoreMemberResetPasswordResult.fromJson(Map<String, dynamic> json) {
    return StoreMemberResetPasswordResult(
      code: json['code'] as String,
      expiresAt: DateTime.parse(json['expires_at'] as String),
    );
  }
}
