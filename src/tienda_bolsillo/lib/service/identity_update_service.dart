import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/document_attachment.dart';
import 'package:tienda_bolsillo/models/enums.dart';

class IdentityUpdateException implements Exception {
  final String message;
  final int? statusCode;
  IdentityUpdateException(this.message, {this.statusCode});
  @override
  String toString() => message;
}

class SolicitudActualizacionModel {
  final int id;
  final int? clienteId;
  final int? proveedorId;
  final String? preTipoIdentificacion;
  final String? preNumeroIdentificacion;
  final String? preRuc;
  final String? preRazonSocial;
  final DateTime? preFechaNacimiento;
  final String? preTipoPersona;
  final bool? preEsExtranjero;
  final String? preTipoIdentificacionRepresentante;
  final String? preNumeroIdentificacionRepresentante;
  final String? prePrimerNombreRepresentante;
  final String? preSegundoNombreRepresentante;
  final String? preApellidoPaternoRepresentante;
  final String? preApellidoMaternoRepresentante;
  final DateTime? preFechaNacimientoRepresentante;
  final String? preSexoRepresentante;
  final EstadoSolicitudActualizacionEnum estado;
  final bool autoAprobado;
  final String? motivoRechazo;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<DocumentoStagingModel> documentos;

  SolicitudActualizacionModel({
    required this.id,
    this.clienteId,
    this.proveedorId,
    this.preTipoIdentificacion,
    this.preNumeroIdentificacion,
    this.preRuc,
    this.preRazonSocial,
    this.preFechaNacimiento,
    this.preTipoPersona,
    this.preEsExtranjero,
    this.preTipoIdentificacionRepresentante,
    this.preNumeroIdentificacionRepresentante,
    this.prePrimerNombreRepresentante,
    this.preSegundoNombreRepresentante,
    this.preApellidoPaternoRepresentante,
    this.preApellidoMaternoRepresentante,
    this.preFechaNacimientoRepresentante,
    this.preSexoRepresentante,
    required this.estado,
    this.autoAprobado = false,
    this.motivoRechazo,
    required this.createdAt,
    required this.updatedAt,
    required this.documentos,
  });

  bool get isPendiente => estado == EstadoSolicitudActualizacionEnum.pendiente;
  bool get isAprobado => estado == EstadoSolicitudActualizacionEnum.aprobado;
  bool get isRechazado => estado == EstadoSolicitudActualizacionEnum.rechazado;

  factory SolicitudActualizacionModel.fromJson(Map<String, dynamic> json) {
    return SolicitudActualizacionModel(
      id: json['id'] as int,
      clienteId: json['cliente_id'] as int?,
      proveedorId: json['proveedor_id'] as int?,
      preTipoIdentificacion: json['pre_tipo_identificacion'] as String?,
      preNumeroIdentificacion: json['pre_numero_identificacion'] as String?,
      preRuc: json['pre_ruc'] as String?,
      preRazonSocial: json['pre_razon_social'] as String?,
      preFechaNacimiento: json['pre_fecha_nacimiento'] != null
          ? DateTime.tryParse(json['pre_fecha_nacimiento'] as String)
          : null,
      preTipoPersona: json['pre_tipo_persona'] as String?,
      preEsExtranjero: json['pre_es_extranjero'] as bool?,
      preTipoIdentificacionRepresentante:
          json['pre_tipo_identificacion_representante'] as String?,
      preNumeroIdentificacionRepresentante:
          json['pre_numero_identificacion_representante'] as String?,
      prePrimerNombreRepresentante:
          json['pre_primer_nombre_representante'] as String?,
      preSegundoNombreRepresentante:
          json['pre_segundo_nombre_representante'] as String?,
      preApellidoPaternoRepresentante:
          json['pre_apellido_paterno_representante'] as String?,
      preApellidoMaternoRepresentante:
          json['pre_apellido_materno_representante'] as String?,
      preFechaNacimientoRepresentante:
          json['pre_fecha_nacimiento_representante'] != null
          ? DateTime.tryParse(
              json['pre_fecha_nacimiento_representante'] as String,
            )
          : null,
      preSexoRepresentante: json['pre_sexo_representante'] as String?,
      estado: EstadoSolicitudActualizacionEnum.fromString(
        json['estado'] as String,
      ),
      autoAprobado: json['auto_aprobado'] as bool? ?? false,
      motivoRechazo: json['motivo_rechazo'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      documentos: ((json['documentos'] as List?) ?? [])
          .map((d) => DocumentoStagingModel.fromJson(d as Map<String, dynamic>))
          .toList(),
    );
  }
}

class DocumentoStagingModel {
  final int id;
  final String tipoDocumento;
  final String nombreArchivo;
  final String mimeType;
  final int orden;
  final String estado;

  DocumentoStagingModel({
    required this.id,
    required this.tipoDocumento,
    required this.nombreArchivo,
    required this.mimeType,
    required this.orden,
    required this.estado,
  });

  factory DocumentoStagingModel.fromJson(Map<String, dynamic> json) {
    return DocumentoStagingModel(
      id: json['id'] as int,
      tipoDocumento: json['tipo_documento'] as String,
      nombreArchivo: json['nombre_archivo'] as String,
      mimeType: json['mime_type'] as String,
      orden: json['orden'] as int,
      estado: json['estado'] as String,
    );
  }
}

class IdentityUpdateService {
  final http.Client _client;
  final String _baseUrl;

  IdentityUpdateService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  void dispose() => _client.close();

  // ── Helpers ───────────────────────────────────────────────────────────────

  IdentityUpdateException _fromResponse(http.Response res) {
    try {
      final body = jsonDecode(res.body);
      final detail = body['detail'] ?? body['message'] ?? res.reasonPhrase;
      return IdentityUpdateException(
        detail.toString(),
        statusCode: res.statusCode,
      );
    } catch (_) {
      return IdentityUpdateException(res.body, statusCode: res.statusCode);
    }
  }

  // ── Enviar solicitud de actualización (Cliente) ───────────────────────────

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// [tipoPersona] es una de 'NATURAL' | 'JURIDICA' |
  /// 'EXTRANJERO_NO_NACIONALIZADO' | 'EXTRANJERO_NACIONALIZADO'; el backend
  /// deriva la tripleta tipo_persona/es_extranjero/tipo_identificacion de ahí.
  Future<SolicitudActualizacionModel> submitClienteUpdate({
    required int clienteId,
    required String tipoPersona,
    required String numeroIdentificacion,
    required List<DocumentAttachment> documentos,
    DateTime? fechaNacimiento,
    String? primerNombre,
    String? segundoNombre,
    String? apellidoPaterno,
    String? apellidoMaterno,
    String? sexo,
    DateTime? fechaConstitucion,
    List<DocumentAttachment>? docsRuc,
    String? tipoIdentificacionRepresentante,
    String? numeroIdentificacionRepresentante,
    String? primerNombreRepresentante,
    String? segundoNombreRepresentante,
    String? apellidoPaternoRepresentante,
    String? apellidoMaternoRepresentante,
    DateTime? fechaNacimientoRepresentante,
    String? sexoRepresentante,
  }) async {
    final uri = Uri.parse('$_baseUrl/identity-updates/customer/$clienteId');
    final payload = jsonEncode({
      'tipo_persona': tipoPersona,
      'numero_identificacion': numeroIdentificacion,
      if (fechaNacimiento != null)
        'fecha_nacimiento': _isoDate(fechaNacimiento),
      if (primerNombre != null) 'primer_nombre': primerNombre,
      if (segundoNombre != null) 'segundo_nombre': segundoNombre,
      if (apellidoPaterno != null) 'apellido_paterno': apellidoPaterno,
      if (apellidoMaterno != null) 'apellido_materno': apellidoMaterno,
      if (sexo != null) 'sexo': sexo,
      if (fechaConstitucion != null)
        'fecha_constitucion': _isoDate(fechaConstitucion),
      if (tipoIdentificacionRepresentante != null)
        'tipo_identificacion_representante': tipoIdentificacionRepresentante,
      if (numeroIdentificacionRepresentante != null)
        'numero_identificacion_representante':
            numeroIdentificacionRepresentante,
      if (primerNombreRepresentante != null)
        'primer_nombre_representante': primerNombreRepresentante,
      if (segundoNombreRepresentante != null)
        'segundo_nombre_representante': segundoNombreRepresentante,
      if (apellidoPaternoRepresentante != null)
        'apellido_paterno_representante': apellidoPaternoRepresentante,
      if (apellidoMaternoRepresentante != null)
        'apellido_materno_representante': apellidoMaternoRepresentante,
      if (fechaNacimientoRepresentante != null)
        'fecha_nacimiento_representante': _isoDate(
          fechaNacimientoRepresentante,
        ),
      if (sexoRepresentante != null) 'sexo_representante': sexoRepresentante,
    });

    final request = http.MultipartRequest('POST', uri);
    request.fields['payload'] = payload;

    for (final doc in documentos) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'documentos',
          doc.bytes,
          filename: doc.filename,
          contentType: MediaType.parse(doc.mimeType),
        ),
      );
    }
    for (final doc in (docsRuc ?? const <DocumentAttachment>[])) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'documento_ruc',
          doc.bytes,
          filename: doc.filename,
          contentType: MediaType.parse(doc.mimeType),
        ),
      );
    }

    debugPrint('[IdentityUpdateService] POST $uri');
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed);
    debugPrint('[IdentityUpdateService] Status: ${response.statusCode}');

    if (response.statusCode == 201) {
      return SolicitudActualizacionModel.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    throw _fromResponse(response);
  }

  // ── Enviar solicitud de actualización (Proveedor) ─────────────────────────

  /// Nivel 1 del registro por niveles de proveedor. El backend exige los 3
  /// tipos de documento por campo separado, no una lista genérica; los
  /// parámetros *Representante solo aplican cuando el tipo de persona es 'J'.
  Future<SolicitudActualizacionModel> submitProveedorUpdate({
    required int proveedorId,
    String? preRuc,
    String? preCedula,
    String? preRazonSocial,
    DateTime? preFechaInicioActividadComercial,
    // 'N' o 'J' -- tipo_persona se mudó a Nivel 1 (migración 097).
    String? preTipoPersona,
    String? primerNombreRepresentante,
    String? segundoNombreRepresentante,
    String? apellidoPaternoRepresentante,
    String? apellidoMaternoRepresentante,
    DateTime? fechaNacimientoRepresentante,
    String? sexoRepresentante,
    // Obligatorios solo si el proveedor todavía no tiene ninguna cuenta
    // bancaria: se crean junto con el certificado para no quedar desconectados.
    int? cuentaBancoId,
    String? cuentaNumeroCuenta,
    String? cuentaTipoCuenta,
    String? cuentaNombreTitular,
    String? cuentaCiRuc,
    String? cuentaEmail,
    required List<DocumentAttachment> documentosRuc,
    required List<DocumentAttachment> documentosCedula,
    List<DocumentAttachment> documentosCertBancario = const [],
    List<DocumentAttachment> documentosNombramiento = const [],
    List<DocumentAttachment> documentosFotosEstablecimiento = const [],
  }) async {
    final uri = Uri.parse('$_baseUrl/identity-updates/provider/$proveedorId');
    final payload = jsonEncode({
      if (preRuc != null) 'pre_ruc': preRuc,
      if (preCedula != null) 'pre_cedula': preCedula,
      if (preRazonSocial != null) 'pre_razon_social': preRazonSocial,
      if (preFechaInicioActividadComercial != null)
        'pre_fecha_inicio_actividad_comercial': _isoDate(
          preFechaInicioActividadComercial,
        ),
      if (preTipoPersona != null) 'pre_tipo_persona': preTipoPersona,
      if (primerNombreRepresentante != null)
        'primer_nombre_representante': primerNombreRepresentante,
      if (segundoNombreRepresentante != null)
        'segundo_nombre_representante': segundoNombreRepresentante,
      if (apellidoPaternoRepresentante != null)
        'apellido_paterno_representante': apellidoPaternoRepresentante,
      if (apellidoMaternoRepresentante != null)
        'apellido_materno_representante': apellidoMaternoRepresentante,
      if (fechaNacimientoRepresentante != null)
        'fecha_nacimiento_representante': _isoDate(
          fechaNacimientoRepresentante,
        ),
      if (sexoRepresentante != null) 'sexo_representante': sexoRepresentante,
      if (cuentaBancoId != null) 'cuenta_banco_id': cuentaBancoId,
      if (cuentaNumeroCuenta != null)
        'cuenta_numero_cuenta': cuentaNumeroCuenta,
      if (cuentaTipoCuenta != null) 'cuenta_tipo_cuenta': cuentaTipoCuenta,
      if (cuentaNombreTitular != null)
        'cuenta_nombre_titular': cuentaNombreTitular,
      if (cuentaCiRuc != null) 'cuenta_ci_ruc': cuentaCiRuc,
      if (cuentaEmail != null) 'cuenta_email': cuentaEmail,
    });

    final request = http.MultipartRequest('POST', uri);
    request.fields['payload'] = payload;

    void addDocs(String field, List<DocumentAttachment> docs) {
      for (final doc in docs) {
        request.files.add(
          http.MultipartFile.fromBytes(
            field,
            doc.bytes,
            filename: doc.filename,
            contentType: MediaType.parse(doc.mimeType),
          ),
        );
      }
    }

    addDocs('documento_ruc', documentosRuc);
    addDocs('documento_cedula', documentosCedula);
    addDocs('documento_cert_bancario', documentosCertBancario);
    addDocs('documento_nombramiento', documentosNombramiento);
    addDocs('documento_fotos_establecimiento', documentosFotosEstablecimiento);

    debugPrint('[IdentityUpdateService] POST $uri');
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed);
    debugPrint('[IdentityUpdateService] Status: ${response.statusCode}');

    if (response.statusCode == 201) {
      return SolicitudActualizacionModel.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    throw _fromResponse(response);
  }

  // ── Consultar mis solicitudes ─────────────────────────────────────────────

  Future<List<SolicitudActualizacionModel>> getMySolicitudesCliente() async {
    final uri = Uri.parse('$_baseUrl/identity-updates/my/customer');
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List;
      return list
          .map(
            (e) =>
                SolicitudActualizacionModel.fromJson(e as Map<String, dynamic>),
          )
          .toList();
    }
    throw _fromResponse(response);
  }

  Future<List<SolicitudActualizacionModel>> getMySolicitudesProveedor() async {
    final uri = Uri.parse('$_baseUrl/identity-updates/my/provider');
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List;
      return list
          .map(
            (e) =>
                SolicitudActualizacionModel.fromJson(e as Map<String, dynamic>),
          )
          .toList();
    }
    throw _fromResponse(response);
  }

  Future<SolicitudActualizacionModel?> getPendienteCliente() async {
    final solicitudes = await getMySolicitudesCliente();
    try {
      return solicitudes.firstWhere((s) => s.isPendiente);
    } catch (_) {
      return null;
    }
  }

  Future<SolicitudActualizacionModel?> getPendienteProveedor() async {
    final solicitudes = await getMySolicitudesProveedor();
    try {
      return solicitudes.firstWhere((s) => s.isPendiente);
    } catch (_) {
      return null;
    }
  }

  /// Retorna la solicitud RECHAZADA más reciente del cliente, o null. Se
  /// usa para mostrar el motivo al volver a completar datos de identidad.
  Future<SolicitudActualizacionModel?> getUltimaRechazadaCliente() async {
    final solicitudes = await getMySolicitudesCliente();
    final rechazadas = solicitudes.where((s) => s.isRechazado).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return rechazadas.isEmpty ? null : rechazadas.first;
  }

  Future<SolicitudActualizacionModel?> getUltimaRechazadaProveedor() async {
    final solicitudes = await getMySolicitudesProveedor();
    final rechazadas = solicitudes.where((s) => s.isRechazado).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return rechazadas.isEmpty ? null : rechazadas.first;
  }
}
