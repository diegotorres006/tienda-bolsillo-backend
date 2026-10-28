import 'package:shared_preferences/shared_preferences.dart';

/// Reglas de negocio configurables en tiempo de ejecución (persistidas en
/// SharedPreferences), a diferencia de [ApiConfig] que usa valores fijos
/// de compilación (`--dart-define`).

class BusinessRulesConfig {
  BusinessRulesConfig._();

  static const int _defaultDomicilioMaxMinutos = 60;
  static const int _defaultRetiroMaxMinutos = 20;

  static const String _keyDomicilioMaxMinutos =
      'business_rules.rapidez_domicilio_max_minutos';
  static const String _keyRetiroMaxMinutos =
      'business_rules.rapidez_retiro_max_minutos';

  /// Minutos máximos de promesa de entrega a domicilio para calificar
  /// como "Rapidez".
  static Future<int> getDomicilioMaxMinutos() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyDomicilioMaxMinutos) ?? _defaultDomicilioMaxMinutos;
  }

  static Future<void> setDomicilioMaxMinutos(int minutos) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyDomicilioMaxMinutos, minutos);
  }

  /// Minutos máximos de promesa de entrega en retiro en el local para
  /// calificar como "Rapidez".
  static Future<int> getRetiroMaxMinutos() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyRetiroMaxMinutos) ?? _defaultRetiroMaxMinutos;
  }

  static Future<void> setRetiroMaxMinutos(int minutos) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyRetiroMaxMinutos, minutos);
  }
}
