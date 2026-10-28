class ApiConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.tiendabolsillo.com/api',
  );

  // Tiempo de expiración del código de verificación (en minutos).
  static const int verificationCodeExpirationMinutes = int.fromEnvironment(
    'VERIFICATION_CODE_EXPIRATION_MINUTES',
    defaultValue: 1 * 60,
  );

  // Se puede sobreescribir con: --dart-define=SIGNUP_PDF_MAX_SIZE_MB=10
  static const int signupPdfMaxSizeMb = int.fromEnvironment(
    'SIGNUP_PDF_MAX_SIZE_MB',
    defaultValue: 10,
  );

  // Se puede sobreescribir con: --dart-define=SIGNUP_IMAGE_MAX_SIZE_MB=4
  static const int signupImageMaxSizeMb = int.fromEnvironment(
    'SIGNUP_IMAGE_MAX_SIZE_MB',
    defaultValue: 4,
  );

  static int get signupImageMaxSizeBytes => signupImageMaxSizeMb * 1024 * 1024;
  static const String termsUrl = 'https://tiendabolsillo.com/terminos';

  static const String privacyUrl =
      'https://tiendabolsillo.com/datos-personales';

  static const String accountDeletionUrl =
      'https://tiendabolsillo.com/eliminacion-cuenta';

  // Se puede sobreescribir con: --dart-define=SUPPORTED_BACKEND_VERSION=1.0.0
  static const String supportedBackendVersion = String.fromEnvironment(
    'SUPPORTED_BACKEND_VERSION',
    defaultValue: '1.0.0',
  );
}
