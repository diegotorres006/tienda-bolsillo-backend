import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';

enum TransaccionState { initial, loading, success, error, empty }

class TransaccionController extends ChangeNotifier {
  final TransaccionService _service;

  TransaccionState _state = TransaccionState.initial;
  String? _errorMessage;
  TransaccionResponse? _currentTransaccion;
  List<TransaccionResponse> _transacciones = [];
  Uint8List? _imagenBytes;

  int? _proveedorId;
  int? _ordenId;
  double? _monto;
  String? _fechaPago;
  File? _comprobanteImage;
  String? _comprobanteBase64;
  int? _cuentaOrigenId;
  int? _cuentaDestinoId;

  bool _disposed = false;

  TransaccionController({TransaccionService? service})
    : _service = service ?? TransaccionService();

  /// Casi todos los métodos de este controller hacen notifyListeners()
  /// después de un await -- si la pantalla dueña (paneles de pago/oferta,
  /// dismissibles) se cierra mientras la petición sigue en vuelo, el
  /// ChangeNotifier ya está disposed y notifyListeners() explota. Este
  /// helper reemplaza todas esas llamadas.
  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  TransaccionState get state => _state;
  String? get errorMessage => _errorMessage;
  TransaccionResponse? get currentTransaccion => _currentTransaccion;
  List<TransaccionResponse> get transacciones => _transacciones;
  Uint8List? get imagenBytes => _imagenBytes;
  bool get isLoading => _state == TransaccionState.loading;

  int? get proveedorId => _proveedorId;
  int? get ordenId => _ordenId;
  double? get monto => _monto;
  String? get fechaPago => _fechaPago;
  File? get comprobanteImage => _comprobanteImage;
  String? get comprobanteBase64 => _comprobanteBase64;
  int? get cuentaOrigenId => _cuentaOrigenId;
  int? get cuentaDestinoId => _cuentaDestinoId;

  void setProveedorId(int id) {
    _proveedorId = id;
    _safeNotify();
  }

  void setOrdenId(int id) {
    _ordenId = id;
    _safeNotify();
  }

  void setMonto(double monto) {
    _monto = monto;
    _safeNotify();
  }

  void setFechaPago(String fecha) {
    _fechaPago = fecha;
    _safeNotify();
  }

  /// Devuelve `false` si no se pudo leer/codificar la imagen (archivo
  /// inaccesible, borrado, etc.) — en ese caso deja `comprobanteImage`/
  /// `comprobanteBase64` en null en vez de quedar desincronizados (la UI
  /// mostrando una foto adjunta mientras el controller no tiene su
  /// base64), que es lo que dejaba llegar hasta "aceptar oferta" con un
  /// comprobante que en realidad nunca se terminó de procesar.
  Future<bool> setComprobanteImage(File? image) async {
    if (image == null) {
      _comprobanteImage = null;
      _comprobanteBase64 = null;
      _safeNotify();
      return true;
    }
    try {
      final bytes = await image.readAsBytes();
      _comprobanteImage = image;
      _comprobanteBase64 = base64Encode(bytes);
      _safeNotify();
      return true;
    } catch (_) {
      _comprobanteImage = null;
      _comprobanteBase64 = null;
      _safeNotify();
      return false;
    }
  }

  void setCuentaOrigenId(int? id) {
    _cuentaOrigenId = id;
    _safeNotify();
  }

  void setCuentaDestinoId(int? id) {
    _cuentaDestinoId = id;
    _safeNotify();
  }

  /// Crear transacción (POST /api/transacciones/)
  Future<bool> createTransaccion() async {
    if (_proveedorId == null || _monto == null || _comprobanteBase64 == null) {
      _errorMessage = 'Negocio, monto y comprobante son requeridos.';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }

    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      TransferenciaCreateRequest? transferenciaReq;
      if (_cuentaDestinoId != null) {
        transferenciaReq = TransferenciaCreateRequest(
          cuentaOrigenId: _cuentaOrigenId,
          cuentaDestinoId: _cuentaDestinoId!,
        );
      }

      final request = TransaccionCreateRequest(
        proveedorId: _proveedorId!,
        montoTotal: _monto!,
        fechaPago: _fechaPago,
        contenidoBase64: _comprobanteBase64!,
        ordenId: _ordenId,
        transferencia: transferenciaReq,
      );
      _currentTransaccion = await _service.createTransaccion(request);
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  /// Crear transacción de pago en el local (POST /api/transacciones/), sin
  /// comprobante ni cuenta bancaria: el cliente pagará directamente al
  /// retirar el pedido. El backend la verifica de inmediato (no hay
  /// comprobante que revisar) y el pedido pasa directo a Entregas, sin
  /// pasar por Cobros.
  Future<bool> createTransaccionPagoLocal() async {
    if (_proveedorId == null || _monto == null) {
      _errorMessage = 'Negocio y monto son requeridos.';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }

    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      final request = TransaccionCreateRequest(
        proveedorId: _proveedorId!,
        montoTotal: _monto!,
        metodoPago: 'CONTRAENTREGA',
        fechaPago: _fechaPago,
        ordenId: _ordenId,
      );
      _currentTransaccion = await _service.createTransaccion(request);
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  /// Actualizar transacción (PUT /api/transacciones/{id})
  Future<bool> updateTransaccion(int transaccionId) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      final updates = TransaccionUpdateRequest(
        montoTotal: _monto,
        fechaPago: _fechaPago,
        contenidoBase64: _comprobanteBase64,
        transferencia: _cuentaDestinoId != null
            ? TransferenciaUpdateRequest(cuentaDestinoId: _cuentaDestinoId)
            : null,
      );

      if (!updates.hasUpdates) {
        _errorMessage = 'No hay cambios para actualizar.';
        _state = TransaccionState.error;
        _safeNotify();
        return false;
      }

      _currentTransaccion = await _service.updateTransaccion(
        transaccionId,
        updates,
      );
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  /// Obtener transacción por ID (GET /api/transacciones/{id})
  Future<void> loadTransaccion(int transaccionId) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _currentTransaccion = await _service.getTransaccionById(transaccionId);
      _state = TransaccionState.success;
      _safeNotify();
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
    }
  }

  Future<void> loadTransaccionByOrden(int ordenId) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _currentTransaccion = await _service.getTransaccionByOrden(ordenId);
      _state = TransaccionState.success;
      _safeNotify();
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
    }
  }

  /// Validar transacción (PATCH /api/transacciones/{id}/validar)
  Future<bool> validarTransaccion(int transaccionId) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _currentTransaccion = await _service.validarTransaccion(transaccionId);
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  /// Anular transacción (PATCH /api/transacciones/{id}/anular)
  Future<bool> anularTransaccion(
    int transaccionId, {
    required String motivo,
    String? nota,
  }) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _currentTransaccion = await _service.anularTransaccion(
        transaccionId,
        motivo: motivo,
        nota: nota,
      );
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  Future<bool> actualizarEntregaEstado(
    int transaccionId,
    DeliveryStatus estado, {
    String? codigoSeguimiento,
    String? observaciones,
  }) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _currentTransaccion = await _service.actualizarEntregaEstado(
        transaccionId,
        EntregaEstadoUpdateRequest(
          estado: estado,
          codigoSeguimiento: codigoSeguimiento,
          observaciones: observaciones,
        ),
      );
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  Future<bool> confirmarEntrega(
    int transaccionId, {
    String? codigoConfirmacion,
  }) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _currentTransaccion = await _service.confirmarEntrega(
        transaccionId,
        codigoConfirmacion: codigoConfirmacion,
      );
      _state = TransaccionState.success;
      _safeNotify();
      return true;
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
      return false;
    }
  }

  /// Listar transacciones por cliente (GET /api/transacciones/cliente/{id})
  Future<void> loadTransaccionesByCliente(int clienteId) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      debugPrint('DEBUG: Consultando transacciones para clienteId: $clienteId');
      final result = await _service.getTransaccionesByCliente(
        clienteId,
        limit: 100,
      );
      _transacciones = result.items;
      debugPrint('DEBUG: Transacciones recibidas: ${_transacciones.length}');
      _state = _transacciones.isEmpty
          ? TransaccionState.empty
          : TransaccionState.success;
      _safeNotify();
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
    }
  }

  /// Obtener imagen de comprobante (GET /api/transacciones/{id}/imagen)
  Future<void> loadTransaccionImagen(int transaccionId) async {
    _state = TransaccionState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      _imagenBytes = await _service.getTransaccionImagenBytes(transaccionId);
      _state = TransaccionState.success;
      _safeNotify();
    } on TransaccionException catch (e) {
      _errorMessage = e.message;
      _state = TransaccionState.error;
      _safeNotify();
    } catch (e) {
      _errorMessage = 'Error inesperado: $e';
      _state = TransaccionState.error;
      _safeNotify();
    }
  }

  void clearForm() {
    _proveedorId = null;
    _ordenId = null;
    _monto = null;
    _fechaPago = null;
    _comprobanteImage = null;
    _comprobanteBase64 = null;
    _cuentaOrigenId = null;
    _cuentaDestinoId = null;
    _errorMessage = null;
    _state = TransaccionState.initial;
    _safeNotify();
  }

  void reset() {
    _state = TransaccionState.initial;
    _errorMessage = null;
    _currentTransaccion = null;
    _transacciones = [];
    _imagenBytes = null;
    clearForm();
  }

  @override
  void dispose() {
    _disposed = true;
    _service.dispose();
    super.dispose();
  }
}
