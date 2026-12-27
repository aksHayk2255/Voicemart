/// Application-wide constants for VoiceMart AI.
class AppConstants {
  AppConstants._();

  static const String appName = 'VoiceMart AI';
  static const String appTagline =
      'Voice-first AI shopping assistant built for everyone';
  static const String appVersion = '0.2.0';

  /// Default FastAPI base URL for the Android emulator.
  /// Override at build/run time with `--dart-define=API_BASE_URL=http://<host>:8000/api/v1`
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1',
  );

  /// Resolves relative backend media paths (e.g. `/static/products/chair_mesh.jpg`)
  /// against the origin of [apiBaseUrl].
  static String? resolveMediaUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final apiUri = Uri.tryParse(apiBaseUrl);
    if (apiUri == null || !apiUri.hasAuthority) return trimmed;
    final normalizedPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '${apiUri.scheme}://${apiUri.authority}$normalizedPath';
  }

  // Named routes
  static const String routeSplash = '/';
  static const String routeWelcome = '/welcome';
  static const String routeModeSelection = '/mode-selection';
  static const String routeLogin = '/login';
  static const String routeRegister = '/register';
  static const String routeHome = '/home';
  static const String routeVoiceAssistant = '/voice-assistant';
  static const String routeSearch = '/search';
  static const String routeShoppingPlan = '/shopping-plan';
  static const String routeProductDetails = '/product-details';
  static const String routeCart = '/cart';
  static const String routeCheckout = '/checkout';
  static const String routeOrderConfirmation = '/order-confirmation';
  static const String routeOrderHistory = '/order-history';
  static const String routeOrderDetails = '/order-details';
  static const String routeProductComparison = '/product-comparison';
  static const String routeSettings = '/settings';

  // SharedPreferences keys
  static const String prefOperatingMode = 'operating_mode';
  static const String prefThemeMode = 'theme_mode';
  static const String prefSpeechRate = 'speech_rate';
  static const String prefSpeechPitch = 'speech_pitch';
  static const String prefSpeechLanguage = 'speech_language';
  static const String prefVoiceOutputEnabled = 'voice_output_enabled';
  static const String prefAutoSpeak = 'auto_speak_screens';
  static const String prefOnboardingComplete = 'onboarding_complete';
  static const String prefUserEmail = 'user_email';
  static const String prefUserName = 'user_name';
  static const String prefUserPhone = 'user_phone';

  static const Map<String, String> supportedLanguages = {
    'en-IN': 'English (India)',
    'en-US': 'English (US)',
    'hi-IN': 'Hindi (India)',
  };
}
