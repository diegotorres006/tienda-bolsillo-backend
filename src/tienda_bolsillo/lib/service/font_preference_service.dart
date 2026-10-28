import 'package:flutter/foundation.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';

/// Fuentes disponibles para elegir en Ajustes. Todas con licencia SIL Open
/// Font License (gratuita para uso comercial), vía el paquete `google_fonts`.
enum AppFontOption {
  onest('onest', 'Predeterminada'),
  nunito('nunito', 'Nunito'),
  montserrat('montserrat', 'Montserrat');

  final String storageKey;
  final String label;

  const AppFontOption(this.storageKey, this.label);

  String get fontFamily => switch (this) {
    AppFontOption.onest => GoogleFonts.onest().fontFamily!,
    AppFontOption.nunito => GoogleFonts.nunito().fontFamily!,
    AppFontOption.montserrat => GoogleFonts.montserrat().fontFamily!,
  };
}

/// Preferencia de tipografía del usuario, persistida en el dispositivo.
/// Actualiza `AppTheme.fontFamily` directamente porque los estilos de
/// `AppTheme` son estáticos y no tienen acceso a un `BuildContext` para
/// leer este servicio vía Provider.
class FontPreferenceService extends ChangeNotifier {
  static const _prefsKey = 'app_font_option';

  AppFontOption _current = AppFontOption.onest;
  AppFontOption get current => _current;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefsKey);
    _current = AppFontOption.values.firstWhere(
      (o) => o.storageKey == saved,
      orElse: () => AppFontOption.onest,
    );
    AppTheme.fontFamily = _current.fontFamily;
  }

  Future<void> setFont(AppFontOption option) async {
    if (_current == option) return;
    _current = option;
    AppTheme.fontFamily = option.fontFamily;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, option.storageKey);
  }
}
