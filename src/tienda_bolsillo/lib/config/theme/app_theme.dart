import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/widgets/centered_toast.dart';
import 'package:tienda_bolsillo/widgets/circle_icon_badge.dart';

class AppTheme {
  AppTheme._();

  // =========================
  // PALETA DE COLORES
  // =========================

  static const Color primaryColor = Color(0xFFDC2626);
  static const Color secondaryColor = Color(0xFF009A4E);

  // --- Base ---
  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);

  // --- Texto (3 niveles de jerarquía, sin más) ---
  static const Color textPrimary = Color(0xFF1E293B);
  static const Color textSecondary = Color(0xFF4B5563);
  static const Color textTertiary = Color(0xFF9CA3AF);

  // --- Superficie y borde ---
  static const Color surfaceSubtle = Color(0xFFFAFAFA);
  static const Color surfaceMuted = Color(0xFFE7E9EC);
  static const Color border = Color(0xFFE0E0E0);
  /// Fondo de las tarjetas de resumen de pedido/oferta/entrega (Pide, Paga,
  /// Oferta, Cobra, Recibe, Entrega) -- mismo azul marino en las seis.
  static const Color summaryCardBackground = Color(0xFF1B2A4A);

  // --- Estado: un color de trazo + un fondo por estado ---
  static const Color errorColor = Color(0xFFE10600);
  static const Color errorBackground = Color(0xFFFFEBEE);
  static const Color successColor = Color(0xFF166534);
  static const Color successBackground = Color(0xFFE8F5E9);
  /// Ámbar oscuro, no amarillo puro: el #FFF200 anterior era ilegible sobre
  /// blanco (contraste ~1.1:1).
  static const Color warningColor = Color(0xFFB45309);
  static const Color warningBackground = Color(0xFFFFF7ED);
  static const Color infoColor = Color(0xFF1565C0);
  static const Color infoBackground = Color(0xFFE3F2FD);
  static const Color purpleColor = Color(0xFF7B1FA2);
  static const Color purpleBackground = Color(0xFFF3E5F5);

  // --- Overlays sobre foto --- (los nombres declaran la opacidad real:
  // el `black54` anterior valía 85%, no 54%)
  static const Color overlayStrong = Color(0xD9000000); // 85%
  static const Color overlayMedium = Color(0xB3000000); // 70%
  static const Color overlayFaint = Color(0x42000000); // 26%

  // --- Tinta sobre superficie oscura ---
  static const Color onDarkStrong = Color(0xB3FFFFFF); // 70%
  static const Color onDarkMedium = Color(0x61FFFFFF); // 38%
  static const Color onDarkFaint = Color(0x3DFFFFFF); // 24%

  // --- Contextos con fondo oscuro propio --- (la pantalla de llamada
  // necesita su propio fondo y un verde que contraste contra él)
  static const Color callBackground = Color(0xFF0D1117);
  static const Color callBackgroundGreen = Color(0xFF0A1E14);
  static const Color callGreenDark = Color(0xFF1E3A2F);
  static const Color successOnDark = Color(0xFF4CD97B);

  static const Color ratingStar = Color(0xFFFFD200);

  // =========================
  // FUENTE GLOBAL
  // =========================

  /// Fuente por defecto de la app. `AppFontOption` (font_preference_service.dart)
  /// la sobreescribe en tiempo de ejecución según la preferencia guardada del usuario.
  static String fontFamily = GoogleFonts.onest().fontFamily!;

  // =========================
  // TIPOGRAFÍA
  // =========================

  // --- Titulares ---
  static const TextStyle displayLarge = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w800,
    color: textPrimary,
    letterSpacing: 0.2,
  );

  static const TextStyle titleLarge = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: textPrimary,
    letterSpacing: 0.25,
  );

  static const TextStyle titleMedium = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: textPrimary,
  );

  static const TextStyle titleSmall = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: textPrimary,
  );

  // --- Cuerpo ---
  static const TextStyle bodyLarge = TextStyle(
    fontSize: 16,
    color: textPrimary,
    height: 1.4,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontSize: 14,
    color: textPrimary,
    height: 1.4,
  );

  static const TextStyle bodyMuted = TextStyle(
    fontSize: 14,
    color: textSecondary,
    height: 1.4,
  );

  static const TextStyle bodySmall = TextStyle(
    fontSize: 13,
    color: textSecondary,
    height: 1.4,
  );

  // --- Énfasis ---
  static const TextStyle label = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: textPrimary,
  );

  static const TextStyle labelSmall = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: textPrimary,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12,
    color: textSecondary,
  );

  static const TextStyle captionStrong = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: textSecondary,
  );

  // 10px es el piso absoluto y solo para etiquetas de sección en mayúsculas;
  // cualquier texto de lectura usa 12 o más.
  static const TextStyle overline = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    color: textTertiary,
    letterSpacing: 0.8,
  );

  // --- Roles con color propio --- (no se fusionan con la escala: llevan
  // un color propio o heredan el del contexto)
  static const TextStyle buttonLabel = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: white,
    letterSpacing: 0.5,
  );

  /// Botones de texto en diálogos: hereda el color del `TextButton` para que
  /// cada acción (destructiva, neutra) conserve el suyo.
  static const TextStyle dialogActionLabel = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle linkLabel = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: secondaryColor,
    decoration: TextDecoration.underline,
  );

  /// Link embebido en texto legal/secundario, mismo tamaño que `bodySmall`
  /// para no desentonar con el resto de la frase.
  static const TextStyle linkLabelSmall = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: secondaryColor,
    decoration: TextDecoration.underline,
  );

  static const TextStyle errorLabel = TextStyle(
    fontSize: 13,
    color: errorColor,
  );

  /// Chips de color sólido: el fondo lo pone el chip, el texto siempre blanco.
  static const TextStyle chipLabel = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: white,
    letterSpacing: 0.8,
  );

  // La barra inferior tiñe sus propias etiquetas; acá solo va el peso, que es
  // lo que distingue la pestaña activa además del color.
  static const TextStyle navLabelSelected = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
  );

  static const TextStyle navLabelUnselected = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w500,
  );

  // --- Sobre foto (identidad de overlay oscuro) ---
  static const TextStyle onDarkTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w800,
    color: white,
  );

  /// "Hola" pequeño arriba del nombre en el Home (cliente y proveedor).
  static const TextStyle onDarkLabel = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: white,
  );

  static const double tabFilterFontSize = 12.0;

  // --- Encabezados de sección en pantallas ---

  // estilo para mostrar en pantallas sin items
  /// Alto fijo del contenedor de estados "sin resultados" — mismo valor en
  /// las 5 pantallas de listas para que el ícono quede a la misma altura.
  static const double emptyStateBoxHeight = 300;

  // --- Labels con énfasis ---

  // Texto tenue (overlayMedium) a tamaño de cuerpo — subtítulos/metadatos.
  // Caption muted (overlayStrong) — la más repetida para texto de apoyo.
  // Etiqueta de sección en MAYÚSCULAS (ej: "RESUMEN DEL PEDIDO")
  // --- Precios y montos ---

  static TextStyle displayTitle({
    double fontSize = 32,
    Color color = primaryColor,
    FontWeight fontWeight = FontWeight.bold,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: 0.5,
    );
  }

  // =========================
  // FORMULARIOS
  // =========================

  static InputDecoration formInputDecoration(
    String label, [
    IconData? icon,
    bool isRequired = false,
  ]) {
    final labelText = isRequired ? '$label *' : label;
    return InputDecoration(
      labelText: labelText,
      labelStyle: const TextStyle(fontSize: 14, color: textSecondary),
      prefixIcon: icon != null
          ? Icon(icon, size: 20, color: textSecondary)
          : null,
      filled: true,
      fillColor: white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius10),
        borderSide: const BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius10),
        borderSide: const BorderSide(color: border),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius10),
        borderSide: const BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius10),
        borderSide: const BorderSide(color: primaryColor, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius10),
        borderSide: const BorderSide(color: errorColor),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius10),
        borderSide: const BorderSide(color: errorColor, width: 1.5),
      ),
    );
  }

  // =========================
  // ESPACIADO
  // =========================

  // Escala de espaciado compactada; no toca minTouchTarget/buttonHeight/
  // inputHeight (accesibles) ni los tamaños de ícono.
  static const double spacing2 = 0.5;
  static const double spacing3 = 1.0;
  static const double spacing4 = 1.5;
  static const double spacing5 = 1.5;
  static const double spacing6 = 2.0;
  static const double spacing7 = 2.5;
  static const double spacing8 = 2.5;
  static const double spacing9 = 3.0;
  static const double spacing10 = 3.5;
  static const double spacing12 = 4.0;
  static const double spacing14 = 4.5;
  static const double spacing15 = 5.0;
  static const double spacing16 = 5.5;
  static const double spacing18 = 6.0;
  static const double spacing20 = 6.5;
  static const double spacing24 = 8.0;
  static const double spacing30 = 10.0;
  static const double spacing36 = 12.0;

  // =========================
  // TAMAÑOS DE ÍCONO
  // =========================

  static const double icon12 = 12.0; // badges, chips compactos
  static const double icon13 = 13.0; // íconos inline muy compactos
  static const double icon14 = 14.0; // texto con ícono inline
  static const double icon15 = 15.0; // íconos de aviso/candado inline
  static const double icon16 = 16.0; // botones secundarios, labels
  static const double icon18 = 18.0; // íconos de acción en barras/appbars
  static const double icon19 =
      19.0; // ícono dentro de IconBadge en tiles de menú
  static const double icon20 = 20.0; // formularios, acciones estándar
  static const double icon22 = 22.0; // botón circular de videollamada
  static const double icon24 = 24.0; // navegación, acciones primarias
  static const double icon28 = 28.0; // íconos de barra IG-style
  static const double icon30 = 30.0; // emoji de calificación, versión compacta
  static const double icon32 = 32.0; // estados vacíos pequeños
  static const double icon34 =
      34.0; // glifo de botón circular grande de llamada
  static const double icon36 = 36.0; // estados vacíos medianos
  static const double icon40 = 40.0; // íconos de diálogo
  static const double icon44 =
      44.0; // botones de acción sobre imagen (offer cards)
  static const double icon45 = 45.0; // emoji de calificación, versión normal
  static const double icon48 = 48.0; // estados vacíos grandes
  static const double icon52 = 52.0; // IconBadge de tarjetas de selección
  static const double icon56 = 56.0; // estados vacíos destacados
  static const double icon60 = 60.0; // glifo del avatar de llamada entrante
  static const double icon64 =
      64.0; // placeholder de imagen a pantalla completa
  static const double icon74 = 74.0; // pantalla de actualización requerida
  static const double icon80 = 80.0; // pantalla de éxito de confirmación

  static const double iconXCompensation = 1.2;
  static const double swipeActionIconSize = 44.0;
  static const double filterActiveDotSize = 8.0;
  static const double filterMenuWidth = 240.0;

  // =========================
  // TARJETA DE OFERTA / PEDIDO (overlay sobre imagen oscura)
  // =========================

  // Tamaño de ícono de acción sobre imagen (sin círculo, estilo plano)
  static const double cardOverlayIconSize = icon32;
  // Precio principal sobre imagen de oferta
  static const EdgeInsets fullscreenCardButtonPadding = EdgeInsets.symmetric(
    vertical: spacing9,
  );

  static const EdgeInsets positionPillPadding = EdgeInsets.symmetric(
    horizontal: spacing12,
    vertical: spacing6,
  );

  static const BoxDecoration fullscreenCardScrim = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.transparent, overlayStrong, black],
      stops: [0.80, 0.94, 1.0],
    ),
  );

  // =========================
  // RADII
  // =========================

  static const double radius2 = 2.0;
  static const double radius3 = 3.0;
  static const double radius4 = 4.0;
  static const double radius5 = 5.0;
  static const double radius6 = 6.0;
  static const double radius8 = 8.0;
  static const double radius10 = 10.0;
  static const double radius12 = 12.0;
  static const double radius18 = 18.0;
  static const double radiusFull = 999.0;

  static const double callControlPanelRadius = 30.0;

  static const double borderRadius = radius10;
  static const double borderRadiusSmall = radius6;
  // Radio canónico de TODOS los botones de la app — cualquier botón nuevo
  // debe usar este valor en vez de hardcodear su propio radio.
  static const double borderRadiusLarge = radius12;

  // =========================
  // DIMENSIONES FIJAS
  // =========================

  static const double buttonHeight = 48.0;
  static const double buttonHeightLarge = 52.0;
  static const double buttonHeightXLarge = 56.0;
  static const double inputHeight = 48.0;

  static const double minTouchTarget = 48.0;

  static const double emptyStateIconCircle = 84.0;
  static const double photoPickerCircle = 72.0;
  static const double brandLogoSize = 32.0;
  static const double avatarRadiusSM = 18.0;

  static const double cardBorderWidth = 1.0;

  static const double inputFieldBorderRadius = 11.0;
  static const double tiendaBolsilloTitleFontSize = 32.0;

  static const double logoSizeFraction = 0.17;
  static const double logoSizeMin = 80.0;
  static const double logoSizeMax = 140.0;

  static const double bannerHeight = 240.0;
  static const double bannerHeightCompact = 180.0;
  static const double bannerAspectRatio = 16 / 9;
  static const Duration bannerAutoScrollInterval = Duration(seconds: 8);

  // =========================
  // RESPONSIVE
  // =========================
  // Factor de escala relativo al ancho de referencia (375); los valores
  // fijos se multiplican por este factor para no deformarse.

  static const double _referenceWidth = 375.0;
  static const double minScaleFactor = 0.85;
  static const double maxScaleFactor = 1.2;

  static double scaleFactor(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return (width / _referenceWidth).clamp(minScaleFactor, maxScaleFactor);
  }

  static double scale(BuildContext context, double value) =>
      value * scaleFactor(context);

  static double scaleText(BuildContext context, double value) =>
      value * scaleFactor(context).clamp(1.0, maxScaleFactor);

  /// Aclara (`amount` > 0) u oscurece (`amount` < 0) un color en el eje de
  /// luminosidad HSL. Usado para los degradados "glossy" tipo Aqua.
  static Color shade(Color color, double amount) {
    final hsl = HSLColor.fromColor(color);
    final lightness = (hsl.lightness + amount).clamp(0.0, 1.0);
    return hsl.withLightness(lightness).toColor();
  }

  // =========================
  // DIÁLOGOS / MODALES
  // =========================

  static const double dialogRadius = 15.0;
  static const double dialogButtonRadius = borderRadiusLarge;
  static const double dialogButtonHeight = 48.0;
  static const double dialogIconCircleSize = 56.0;
  static const double dialogIconSize = 28.0;
  static const double dialogLargeIconCircleSize = 72.0;
  static const double dialogLargeIconSize = 40.0;

  static const EdgeInsets dialogTitlePadding = EdgeInsets.fromLTRB(
    12,
    12,
    12,
    0,
  );
  static const EdgeInsets dialogContentPadding = EdgeInsets.fromLTRB(
    12,
    10,
    12,
    4,
  );
  static const EdgeInsets dialogActionsPadding = EdgeInsets.fromLTRB(
    12,
    8,
    12,
    10,
  );
  static const EdgeInsets toggleCardPadding = EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 0,
  );
  static const EdgeInsets personaCardPadding = EdgeInsets.symmetric(
    vertical: 5,
    horizontal: 4,
  );

  static const double personaCardIconSize = 20.0;
  static const double outlinedActionButtonHeight = 40.0;
  static const EdgeInsets outlinedActionButtonPadding = EdgeInsets.symmetric(
    horizontal: 9,
    vertical: 0,
  );
  static const double outlinedActionButtonIconSize = 16.0;

  // =========================
  // SOMBRAS
  // =========================

  static const List<BoxShadow> shadowSmall = [
    BoxShadow(color: Color(0x1A000000), blurRadius: 4, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> shadowMedium = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 4)),
  ];

  static const List<BoxShadow> shadowLarge = [
    BoxShadow(color: Color(0x24000000), blurRadius: 16, offset: Offset(0, 8)),
  ];

  // =========================
  // BOTONES GLOSSY
  // =========================
  static const double glossyPressedScale = 0.96;
  static const Duration glossyAnimationDuration = Duration(milliseconds: 90);
  static const double glossyBorderWidth = 1.0;
  static const double glossyShadowBlur = 10.0;
  static const double glossyShadowOffsetY = 5.0;
  static const double glossySheenStop = 0.12;
  static const double glossySheenAmount = 0.22;
  static const double glossyLightAmount = 0.14;
  static const double glossyLightAmountPressed = 0.02;
  static const double glossyDarkAmount = -0.12;
  static const double glossyBorderShadeAmount = -0.22;
  static const double glossyShadowShadeAmount = -0.3;
  static const double glossyShadowAlpha = 0.45;

  // =========================
  // FACTURA
  // =========================

  static BoxDecoration get invoiceContainerDecoration => BoxDecoration(
    color: const Color(0xFFFAFAFA),
    borderRadius: BorderRadius.circular(borderRadius),
    border: Border.all(color: border, width: 1),
    boxShadow: shadowSmall,
  );

  static BoxDecoration get invoiceHeaderDecoration => BoxDecoration(
    color: const Color(0xFFF5F5F5),
    border: Border(bottom: BorderSide(color: border, width: 2)),
  );

  // =========================
  // HELPERS DE APPBAR
  // =========================

  static AppBar standardAppBar(
    BuildContext context,
    String title, {
    List<Widget>? actions,
    Widget? leading,
    bool centerTitle = true,
  }) {
    return AppBar(
      title: Text(title),
      actions: actions,
      leading:
          leading ??
          (Navigator.canPop(context)
              ? IconButton(
                  icon: const CircleIconBadge(
                    child: Icon(LucideIcons.chevronLeft),
                  ),
                  onPressed: () => Navigator.pop(context),
                )
              : null),
      centerTitle: centerTitle,
    );
  }

  // =========================
  // HELPERS DE SNACKBAR
  // =========================

  /// Aviso centrado en pantalla -- ver `CenteredToast`. Reemplaza al
  /// `SnackBar` anclado abajo, que en varias pantallas quedaba tapado por
  /// una píldora de acciones flotante en esa misma franja inferior.
  static void showSuccessToast(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) => CenteredToast.show(
    context,
    message: message,
    backgroundColor: successColor,
    icon: LucideIcons.checkCircle,
    duration: duration,
  );

  static void showErrorToast(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) => CenteredToast.show(
    context,
    message: message,
    backgroundColor: errorColor,
    icon: LucideIcons.circleAlert,
    duration: duration,
  );

  static void showWarningToast(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) => CenteredToast.show(
    context,
    message: message,
    backgroundColor: warningColor,
    icon: LucideIcons.triangleAlert,
    duration: duration,
  );

  // =========================
  // TEMA DE MATERIAL DESIGN
  // =========================

  static ThemeData get lightTheme {
    final baseTextTheme = const TextTheme(
      displayLarge: displayLarge,
      displayMedium: titleLarge,
      displaySmall: titleMedium,
      headlineLarge: displayLarge,
      headlineMedium: titleLarge,
      headlineSmall: titleMedium,
      titleLarge: titleLarge,
      titleMedium: titleMedium,
      titleSmall: titleSmall,
      bodyLarge: bodyLarge,
      bodyMedium: bodyMedium,
      bodySmall: bodySmall,
      labelLarge: buttonLabel,
      labelMedium: label,
      labelSmall: caption,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: fontFamily,
      primaryColor: primaryColor,
      scaffoldBackgroundColor: white,
      colorScheme: const ColorScheme.light(
        primary: primaryColor,
        secondary: secondaryColor,
        tertiary: secondaryColor,
        error: errorColor,
        surface: white,
        onPrimary: white,
        onSecondary: white,
        onSurface: textPrimary,
        onError: white,
      ),
      textTheme: GoogleFonts.onestTextTheme(baseTextTheme),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceSubtle,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadiusSmall),
          borderSide: const BorderSide(color: border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadiusSmall),
          borderSide: const BorderSide(color: border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadiusSmall),
          borderSide: const BorderSide(color: primaryColor, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadiusSmall),
          borderSide: const BorderSide(color: errorColor, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadiusSmall),
          borderSide: const BorderSide(color: errorColor, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: spacing12,
          vertical: spacing12,
        ),
        labelStyle: bodyMedium,
        hintStyle: bodySmall,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: white,
          elevation: 0,
          minimumSize: const Size(double.infinity, buttonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(borderRadiusLarge),
          ),
          textStyle: buttonLabel.copyWith(fontFamily: fontFamily),
          padding: const EdgeInsets.symmetric(
            horizontal: spacing18,
            vertical: spacing12,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textSecondary,
          textStyle: linkLabel.copyWith(fontFamily: fontFamily),
          padding: const EdgeInsets.symmetric(
            horizontal: spacing12,
            vertical: spacing6,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadiusLarge),
        ),
        side: BorderSide.none,
        checkmarkColor: white,
        color: WidgetStateProperty.resolveWith<Color>((states) {
          final isSelected = states.contains(WidgetState.selected);
          final isPressed = states.contains(WidgetState.pressed);
          final isDisabled = states.contains(WidgetState.disabled);

          if (isDisabled && isSelected) {
            return primaryColor.withValues(alpha: 0.45);
          }
          if (isDisabled) return surfaceSubtle.withValues(alpha: 0.7);
          if (isSelected && isPressed) {
            return primaryColor.withValues(alpha: 0.9);
          }
          if (isSelected) return primaryColor;
          if (isPressed) return const Color(0xFFEAEAEA);
          return surfaceSubtle;
        }),
      ),
      // Centraliza el look del calendario (CalendarDatePicker / showDatePicker)
      datePickerTheme: DatePickerThemeData(
        backgroundColor: white,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: primaryColor,
        headerForegroundColor: white,
        headerHeadlineStyle: titleLarge.copyWith(
          fontFamily: fontFamily,
          color: white,
        ),
        headerHelpStyle: captionStrong.copyWith(
          fontFamily: fontFamily,
          color: white,
        ),
        weekdayStyle: captionStrong.copyWith(fontFamily: fontFamily),
        dayStyle: bodyMedium.copyWith(fontFamily: fontFamily),
        yearStyle: bodyMedium.copyWith(fontFamily: fontFamily),
        todayForegroundColor: const WidgetStatePropertyAll(primaryColor),
        todayBorder: const BorderSide(color: primaryColor),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return white;
          if (states.contains(WidgetState.disabled)) return textTertiary;
          return textPrimary;
        }),
        dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primaryColor;
          return null;
        }),
        yearForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return white;
          return textPrimary;
        }),
        yearBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primaryColor;
          return null;
        }),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius12),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: titleMedium.copyWith(fontFamily: fontFamily),
        iconTheme: const IconThemeData(color: textPrimary),
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          side: const BorderSide(color: border, width: 1),
        ),
        color: white,
      ),
    );
  }
}
