/// Application-wide constants for VoiceMart AI.
class AppConstants {
  AppConstants._();

  static const String appName = 'VoiceMart AI';
  static const String appTagline =
      'Voice-first AI shopping assistant built for everyone';
  static const String appVersion = '0.2.0';

  static const bool isReleaseBuild = bool.fromEnvironment('dart.vm.product');

  /// Backend API base URL.
  /// Release builds enforce a non-localhost HTTPS URL (override with `--dart-define=API_BASE_URL=...`
  /// or `--dart-define-from-file=config/production.json`). Debug builds default to emulator `10.0.2.2`.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: isReleaseBuild
        ? 'https://voicemart-ai-backend-ijmm.onrender.com/api/v1'
        : 'http://10.0.2.2:8000/api/v1',
  );

  /// Returns true only when [rawUrl] is a permanent non-localhost, non-tunnel HTTPS URL.
  static bool isAllowedProductionUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '10.0.2.2' ||
        host == '0.0.0.0' ||
        host == '::1' ||
        host.endsWith('.ngrok-free.dev') ||
        host.endsWith('.ngrok-free.app') ||
        host.endsWith('.ngrok.io')) {
      return false;
    }
    return true;
  }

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
  static const String prefHandsFreeVoiceControl = 'hands_free_voice_control';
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
