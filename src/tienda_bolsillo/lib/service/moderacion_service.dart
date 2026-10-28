import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class ModeracionException implements Exception {
  final String message;
  final int? statusCode;

  ModeracionException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class BloqueoEstado {
  final bool bloqueadoPorMi;
  final bool meBloqueo;

  /// Hay un pago o una entrega sin cerrar con esta contraparte: bloquear
  /// sigue siendo inmediato, pero el backend exige un motivo y deja un caso
  /// para la mesa de ayuda.
  final bool requiereMotivo;

  const BloqueoEstado({
    required this.bloqueadoPorMi,
    required this.meBloqueo,
    this.requiereMotivo = false,
  });

  factory BloqueoEstado.fromJson(Map<String, dynamic> json) {
    return BloqueoEstado(
      bloqueadoPorMi: json['bloqueado_por_mi'] as bool? ?? false,
      meBloqueo: json['me_bloqueo'] as bool? ?? false,
      requiereMotivo: json['bloqueo_requiere_motivo'] as bool? ?? false,
    );
  }
}

/// Motivos de reporte, mismo set que valida el backend (`chk_reporte_motivo`).
enum MotivoReporte {
  acosoOLenguajeAbusivo('ACOSO_O_LENGUAJE_ABUSIVO', 'Acoso o lenguaje abusivo'),
  estafaOFraude('ESTAFA_O_FRAUDE', 'Estafa o fraude'),
  contenidoInapropiado('CONTENIDO_INAPROPIADO', 'Contenido inapropiado'),
  spam('SPAM', 'Spam'),
  otro('OTRO', 'Otro');

  final String value;
  final String label;

  const MotivoReporte(this.value, this.label);
}

/// Reportar y bloquear usuarios dentro de un chat (moderación mínima de
/// contenido generado por usuario, requerida por Apple Guideline 1.2).
class ModeracionService {
  final http.Client _client;
  final String _baseUrl;

  ModeracionService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  Future<BloqueoEstado> estadoBloqueo(int conversacionId) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/moderacion/conversaciones/$conversacionId/estado',
      );
      final res = await _client.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        return BloqueoEstado.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>,
        );
      }
      throw ModeracionException(
        _extractDetail(res).isEmpty
            ? 'No se pudo consultar el estado de bloqueo.'
            : _extractDetail(res),
        statusCode: res.statusCode,
      );
    } on ModeracionException {
      rethrow;
    } catch (_) {
      throw ModeracionException(AppErrorMessages.networkError);
    }
  }

  /// `motivo` solo es obligatorio si [BloqueoEstado.requiereMotivo].
  Future<void> bloquear(int conversacionId, {MotivoReporte? motivo}) async {
    await _postEsperando204(
      '$_baseUrl/moderacion/conversaciones/$conversacionId/bloquear',
      action: 'bloquear a este usuario',
      body: motivo == null ? null : {'motivo': motivo.value},
    );
  }

  Future<void> desbloquear(int conversacionId) async {
    await _postEsperando204(
      '$_baseUrl/moderacion/conversaciones/$conversacionId/desbloquear',
      action: 'desbloquear a este usuario',
    );
  }

  Future<void> reportar(
    int conversacionId,
    MotivoReporte motivo, {
    String? descripcion,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/moderacion/conversaciones/$conversacionId/reportar',
      );
      final body = <String, dynamic>{'motivo': motivo.value};
      if (descripcion != null && descripcion.trim().isNotEmpty) {
        body['descripcion'] = descripcion.trim();
      }
      final res = await _client
          .post(uri, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 201) return;
      throw ModeracionException(
        _extractDetail(res).isEmpty
            ? 'No se pudo enviar el reporte.'
            : _extractDetail(res),
        statusCode: res.statusCode,
      );
    } on ModeracionException {
      rethrow;
    } catch (_) {
      throw ModeracionException(AppErrorMessages.networkError);
    }
  }

  Future<void> _postEsperando204(
    String url, {
    required String action,
    Map<String, dynamic>? body,
  }) async {
    try {
      final uri = Uri.parse(url);
      final res =
          await (body == null
                  ? _client.post(uri)
                  : _client.post(uri, body: jsonEncode(body)))
              .timeout(const Duration(seconds: 15));
      if (res.statusCode == 204) return;
      throw ModeracionException(
        _extractDetail(res).isEmpty
            ? 'No se pudo $action.'
            : _extractDetail(res),
        statusCode: res.statusCode,
      );
    } on ModeracionException {
      rethrow;
    } catch (_) {
      throw ModeracionException(AppErrorMessages.networkError);
    }
  }

  String _extractDetail(http.Response response) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return (body['detail'] ?? body['message'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  void dispose() => _client.close();
}
