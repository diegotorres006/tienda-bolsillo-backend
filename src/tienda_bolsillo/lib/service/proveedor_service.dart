import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/service/image_fetch.dart';
import 'package:tienda_bolsillo/core/http/authenticated_http_client.dart';
import 'package:tienda_bolsillo/models/proveedor_model.dart';
import 'package:tienda_bolsillo/models/cumplimiento_model.dart';
import 'package:tienda_bolsillo/models/metricas_negocio_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

class ProveedorException implements Exception {
  final String message;
  final int? statusCode;

  ProveedorException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ProveedorService {
  /// Obtiene un proveedor por su ID
  /// Endpoint: GET /api/providers/{id}
  Future<ProveedorResponse> getProviderById(int proveedorId) async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/$proveedorId');
      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw ProveedorException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return ProveedorResponse.fromJson(data);
      } else if (response.statusCode == 401) {
        throw ProveedorException('Sesión expirada.', statusCode: 401);
      } else if (response.statusCode == 404) {
        throw ProveedorException('Negocio no encontrado.', statusCode: 404);
      } else if (response.statusCode >= 500) {
        throw ProveedorException(
          'Error del servidor.',
          statusCode: response.statusCode,
        );
      } else {
        throw ProveedorException(
          'Error al obtener negocio: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } on ProveedorException {
      rethrow;
    } catch (e) {
      throw ProveedorException(AppErrorMessages.networkError);
    }
  }

  final http.Client _client;
  final String _baseUrl;

  ProveedorService({String? baseUrl})
    : _client = AuthenticatedHttpClient(http.Client()),
      _baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  /// Actualiza el perfil del proveedor autenticado (PUT
  /// /api/providers/{proveedor_id}); solo envía los campos no nulos.
  Future<ProveedorResponse> updateProvider(
    int proveedorId,
    Map<String, dynamic> payload,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/$proveedorId');

      debugPrint('[ProveedorService] PUT $uri');

      final response = await _client
          .put(uri, body: jsonEncode(payload))
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw ProveedorException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );

      debugPrint('[ProveedorService] Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return ProveedorResponse.fromJson(data);
      } else if (response.statusCode == 401) {
        throw ProveedorException(
          'Sesion expirada. Inicia sesion nuevamente.',
          statusCode: 401,
        );
      } else if (response.statusCode == 403) {
        throw ProveedorException(
          'No tienes permisos para editar este perfil.',
          statusCode: 403,
        );
      } else if (response.statusCode == 422) {
        String detail = '';
        try {
          final body = jsonDecode(response.body);
          final d = body['detail'];
          detail = d is List
              ? d
                    .map((e) => '${e['loc']?.last ?? ''}: ${e['msg'] ?? ''}')
                    .join(', ')
              : d?.toString() ?? '';
        } catch (_) {}
        throw ProveedorException(
          detail.isEmpty ? 'Datos inválidos.' : detail,
          statusCode: 422,
        );
      } else if (response.statusCode >= 500) {
        throw ProveedorException(
          'Error del servidor. Intenta mas tarde.',
          statusCode: response.statusCode,
        );
      } else {
        throw ProveedorException(
          'Error al actualizar: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } on ProveedorException {
      rethrow;
    } catch (e) {
      debugPrint('[ProveedorService] Error: $e');
      throw ProveedorException(AppErrorMessages.networkError);
    }
  }

  /// Obtiene el proveedor autenticado con sus locales (GET /api/providers/).
  /// GET /providers/me/cumplimiento — null si no se pudo consultar.
  Future<CumplimientoResponse?> getMiCumplimiento() async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/me/cumplimiento');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return CumplimientoResponse.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  String _comoFecha(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// GET /providers/me/metricas — null si no se pudo consultar. Sin
  /// fechas, el backend responde los últimos 30 días.
  Future<MetricasNegocio?> getMisMetricas({
    DateTime? desde,
    DateTime? hasta,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/me/metricas').replace(
        queryParameters: {
          if (desde != null) 'fecha_desde': _comoFecha(desde),
          if (hasta != null) 'fecha_hasta': _comoFecha(hasta),
        },
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return MetricasNegocio.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  /// GET /providers/me/metricas/serie — para el gráfico de evolución en el
  /// tiempo. Null si no se pudo consultar.
  Future<MetricasSerie?> getMiSerieMetricas({
    DateTime? desde,
    DateTime? hasta,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/me/metricas/serie').replace(
        queryParameters: {
          if (desde != null) 'fecha_desde': _comoFecha(desde),
          if (hasta != null) 'fecha_hasta': _comoFecha(hasta),
        },
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return MetricasSerie.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  /// GET /providers/me/metricas/categorias — para el gráfico de pastel.
  /// Lista vacía (no null) si no se pudo consultar.
  Future<List<MetricaCategoria>> getMisMetricasPorCategoria({
    DateTime? desde,
    DateTime? hasta,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/me/metricas/categorias')
          .replace(
            queryParameters: {
              if (desde != null) 'fecha_desde': _comoFecha(desde),
              if (hasta != null) 'fecha_hasta': _comoFecha(hasta),
            },
          );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return [];
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return (body['categorias'] as List<dynamic>? ?? [])
          .map((c) => MetricaCategoria.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// GET /providers/me/metricas/dia-semana — para el gráfico de patrón por
  /// día de la semana. Lista vacía (no null) si no se pudo consultar.
  Future<List<MetricaDiaSemana>> getMisMetricasPorDiaSemana({
    DateTime? desde,
    DateTime? hasta,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/me/metricas/dia-semana')
          .replace(
            queryParameters: {
              if (desde != null) 'fecha_desde': _comoFecha(desde),
              if (hasta != null) 'fecha_hasta': _comoFecha(hasta),
            },
          );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return [];
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return (body['dias'] as List<dynamic>? ?? [])
          .map((d) => MetricaDiaSemana.fromJson(d as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<ProveedorResponse> getAuthenticatedProvider() async {
    try {
      final uri = Uri.parse('$_baseUrl/providers/');

      debugPrint('[ProveedorService] GET $uri');

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw ProveedorException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );

      debugPrint('[ProveedorService] Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return ProveedorResponse.fromJson(data);
      } else if (response.statusCode == 401) {
        throw ProveedorException(
          'Sesion expirada. Inicia sesion nuevamente.',
          statusCode: 401,
        );
      } else if (response.statusCode == 403) {
        throw ProveedorException(
          'No tienes permisos de negocio.',
          statusCode: 403,
        );
      } else if (response.statusCode == 404) {
        throw ProveedorException('Negocio no encontrado.', statusCode: 404);
      } else if (response.statusCode >= 500) {
        throw ProveedorException(
          'Error del servidor. Intenta mas tarde.',
          statusCode: response.statusCode,
        );
      } else {
        throw ProveedorException(
          'Error al obtener negocio: HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } on ProveedorException {
      rethrow;
    } catch (e) {
      debugPrint('[ProveedorService] Error: $e');
      throw ProveedorException(AppErrorMessages.networkError);
    }
  }

  /// Obtiene las categorias asociadas a un proveedor (GET
  /// /api/providers/me/categories?provider_id={id}).
  Future<List<CategoriaOption>> getProviderBusinessCategories(
    int providerId,
  ) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/providers/me/categories?provider_id=$providerId',
      );

      final response = await _client
          .get(uri)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              throw ProveedorException(
                'Tiempo de espera agotado. Intenta de nuevo.',
              );
            },
          );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as List<dynamic>;
        final categorias = data
            .map((e) => CategoriaOption.fromJson(e as Map<String, dynamic>))
            .toList();
        categorias.sort(
          (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()),
        );
        return categorias;
      }

      if (response.statusCode == 404) {
        return <CategoriaOption>[];
      }

      throw ProveedorException(
        'Error al obtener categorias: HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
    } on ProveedorException {
      rethrow;
    } catch (e) {
      throw ProveedorException(AppErrorMessages.networkError);
    }
  }

  /// Crea una imagen de perfil (proveedor sin foto previa); POST
  /// /api/profile/provider/image.
  Future<String> createProfileImage(String base64) async {
    try {
      final uri = Uri.parse('$_baseUrl/profile/provider/image');
      final response = await _client
          .post(uri, body: jsonEncode({'contenido_base64': base64}))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['id'] as String;
      }
      throw ProveedorException(
        'Error al subir imagen: HTTP ${response.statusCode}',
      );
    } on ProveedorException {
      rethrow;
    } catch (e) {
      throw ProveedorException(AppErrorMessages.networkError);
    }
  }

  /// Actualiza la imagen de perfil existente (PUT
  /// /api/profile/provider/image).
  Future<String> updateProfileImage(String base64) async {
    try {
      final uri = Uri.parse('$_baseUrl/profile/provider/image');
      final response = await _client
          .put(uri, body: jsonEncode({'contenido_base64': base64}))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['id'] as String;
      }
      throw ProveedorException(
        'Error al actualizar imagen: HTTP ${response.statusCode}',
      );
    } on ProveedorException {
      rethrow;
    } catch (e) {
      throw ProveedorException(AppErrorMessages.networkError);
    }
  }

  /// Foto de perfil de un usuario, en binario (GET /api/images/{image_id}).
  Future<Uint8List?> getImageBytes(String imageId) async {
    try {
      return await fetchImageBytes(
        _client,
        Uri.parse('$_baseUrl/images/$imageId'),
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _client.close();
  }
}
