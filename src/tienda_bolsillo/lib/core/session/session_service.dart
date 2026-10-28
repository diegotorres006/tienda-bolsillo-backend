import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';

class SessionService {
  static final SessionService _instance = SessionService._internal();
  factory SessionService() => _instance;
  SessionService._internal();

  // Lock compartido entre _AuthGate y AuthenticatedHttpClient.
  // Evita que dos refreshes arranquen simultáneamente desde distintos puntos.
  static bool _isRefreshing = false;
  static Completer<bool>? _refreshCompleter;

  // Se incrementa en cada clearSession(), para que un performRefresh() en
  // vuelo detecte el logout y descarte el resultado.
  int _sessionEpoch = 0;

  String? _accessToken;
  String? _refreshToken;
  int? _userId;
  int? _clienteId;
  bool _clienteNivelAprobado = false;
  UserRole _userRole = UserRole.unknown;

  bool get isAuthenticated => _accessToken != null;

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  int? get userId => _userId;
  int? get clienteId => _clienteId;
  UserRole get userRole => _userRole;

  /// true solo si el cliente llegó a Nivel 1 aprobado, lo que desbloquea
  /// pedir/pagar/recibir. Se llena junto con `clienteId` en `loadClienteId()`.
  bool get clienteNivelAprobado => _clienteNivelAprobado;

  bool get isProveedor => _userRole == UserRole.proveedor;
  bool get isClienteFinal => _userRole == UserRole.clienteFinal;

  Future<void> loadClienteId() async {
    try {
      final clienteService = ClienteService();
      final cliente = await clienteService.getAuthenticatedCustomer();
      _clienteId = cliente.id;
      _clienteNivelAprobado = cliente.puedeOperar;
      debugPrint('[SessionService] clienteId cargado: $_clienteId');
    } catch (e) {
      debugPrint('[SessionService] Error al cargar clienteId: $e');
      _clienteId = null;
    }
    debugPrint('[SessionService] Valor final de clienteId: $_clienteId');
  }

  /// Actualiza el flag de nivel aprobado sin refetch, para pantallas que
  /// ya recargaron el `Cliente` completo por su cuenta.
  void setClienteNivel(NivelRegistroClienteEnum nivel) {
    _clienteNivelAprobado = nivel == NivelRegistroClienteEnum.n1Aprobado;
  }

  void startSession(AuthResponse auth) {
    _accessToken = auth.accessToken;
    _refreshToken = auth.refreshToken;
    _userId = auth.userId;
    _userRole = auth.userRole;
  }

  /// Persiste los tokens renovados. El refresh token solo se sobreescribe
  /// si viene uno distinto, para no borrar uno válido en sliding window.
  Future<void> updateTokens(AuthResponse auth) async {
    _accessToken = auth.accessToken;
    _userId = auth.userId;
    _userRole = auth.userRole;

    final incomingRefresh = auth.refreshToken;
    final shouldUpdateRefresh =
        incomingRefresh != null && incomingRefresh != _refreshToken;
    if (shouldUpdateRefresh) _refreshToken = incomingRefresh;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', auth.accessToken);
    if (shouldUpdateRefresh) {
      await prefs.setString('refresh_token', incomingRefresh);
    }
  }

  /// Verifica si el access token expira dentro de [thresholdMinutes] minutos.
  /// Devuelve true cuando el token está ausente, expirado o por vencer.
  bool isAccessTokenExpiringSoon({int thresholdMinutes = 5}) {
    final token = _accessToken;
    if (token == null || token.isEmpty) return true;
    try {
      final payload = JwtDecoder.decode(token);
      final exp = payload['exp'];
      if (exp == null) return true;
      final expirationDate = DateTime.fromMillisecondsSinceEpoch(
        (exp as int) * 1000,
      );
      return DateTime.now()
          .add(Duration(minutes: thresholdMinutes))
          .isAfter(expirationDate);
    } catch (_) {
      return true;
    }
  }

  /// Restaura la sesión desde SharedPreferences al iniciar la app. Siempre
  /// restaura el refresh token aunque el access haya expirado.
  Future<bool> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access_token');
      final storedRefresh = prefs.getString('refresh_token');

      // Restaurar el refresh token siempre que exista
      if (storedRefresh != null && storedRefresh.isNotEmpty) {
        _refreshToken = storedRefresh;
      }

      if (token == null || token.isEmpty) return false;

      if (JwtDecoder.isExpired(token)) {
        // Access token expirado; el refresh token queda disponible en memoria
        // para que _AuthGate intente renovarlo.
        return false;
      }

      final payload = JwtDecoder.decode(token);
      _accessToken = token;
      _userId = int.tryParse(payload['sub']?.toString() ?? '') ?? 0;
      _userRole = JwtDecoder.getUserRole(token);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Renueva el par access+refresh token usando el lock compartido:
  /// solo un refresco a la vez, las llamadas concurrentes esperan el resultado.
  Future<bool> performRefresh() async {
    if (_isRefreshing) {
      return await (_refreshCompleter!.future);
    }

    _isRefreshing = true;
    _refreshCompleter = Completer<bool>();
    final epoch = _sessionEpoch;

    try {
      final currentRefreshToken = _refreshToken;
      if (currentRefreshToken == null) {
        _refreshCompleter!.complete(false);
        return false;
      }

      final authService = AuthServiceFactory.create();
      final auth = await authService.refreshAccessToken(currentRefreshToken);

      // Hubo un logout mientras esperábamos la red: descartar el resultado
      // para no resucitar una sesión que el usuario ya cerró.
      if (epoch != _sessionEpoch) {
        _refreshCompleter!.complete(false);
        return false;
      }

      if (auth != null) {
        await updateTokens(auth);
        _refreshCompleter!.complete(true);
        return true;
      } else {
        _refreshCompleter!.complete(false);
        return false;
      }
    } catch (_) {
      _refreshCompleter!.complete(false);
      return false;
    } finally {
      _isRefreshing = false;
      _refreshCompleter = null;
    }
  }

  Future<void> clearSession() async {
    _sessionEpoch++;
    _accessToken = null;
    _refreshToken = null;
    _userId = null;
    _clienteId = null;
    _clienteNivelAprobado = false;
    _userRole = UserRole.unknown;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('access_token');
      await prefs.remove('refresh_token');
    } catch (_) {}
  }
}
