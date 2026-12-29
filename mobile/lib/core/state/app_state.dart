import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/demo_catalog.dart';
import '../../data/demo_orders.dart';
import '../../models/assistant_models.dart';
import '../../models/auth_models.dart';
import '../../models/cart_item.dart';
import '../../models/catalog_intelligence_models.dart';
import '../../models/catalog_models.dart';
import '../../models/order.dart';
import '../../models/product.dart';
import '../../models/recommendation_models.dart';
import '../../models/shopping_plan.dart';
import '../constants/app_constants.dart';
import '../services/api_client.dart';
import '../services/product_repository.dart';
import '../services/token_storage.dart';
import '../services/voice_command_parser.dart';
import '../utils/formatters.dart';

/// Operating modes supported by VoiceMart AI.
enum OperatingMode {
  blindAccessibility,
  regularShopping,
}

/// Authentication lifecycle states.
enum AuthStatus {
  unauthenticated,
  authenticating,
  authenticated,
  error,
}

extension OperatingModeLabels on OperatingMode {
  String get storageValue => switch (this) {
        OperatingMode.blindAccessibility => 'blind_accessibility',
        OperatingMode.regularShopping => 'regular_shopping',
      };

  String get displayName => switch (this) {
        OperatingMode.blindAccessibility => 'Blind Accessibility Mode',
        OperatingMode.regularShopping => 'Regular Shopping Mode',
      };

  String get shortLabel => switch (this) {
        OperatingMode.blindAccessibility => 'Voice-First',
        OperatingMode.regularShopping => 'Visual Mode',
      };

  String get description => switch (this) {
        OperatingMode.blindAccessibility =>
          'Prioritizes voice-first interaction, large controls, spoken feedback, high contrast, and Android TalkBack navigation.',
        OperatingMode.regularShopping =>
          'Conventional visual e-commerce interface with product discovery, search, cart, and optional voice assistant.',
      };

  static OperatingMode fromStorage(String? value) {
    return value == 'regular_shopping'
        ? OperatingMode.regularShopping
        : OperatingMode.blindAccessibility;
  }
}

/// Centralized application state for authentication, preferences, voice, and shopping.
class AppState extends ChangeNotifier {
  AppState({
    ApiClient? apiClient,
    TokenStorage? tokenStorage,
    ProductRepository? productRepository,
  })  : _apiClient = apiClient ?? ApiClient(),
        _tokenStorage = tokenStorage ?? SecureTokenStorage(),
        _activePlan = DemoCatalog.defaultStudySetupPlan(),
        _orders = DemoOrders.initialOrders() {
    _productRepository =
        productRepository ?? ProductRepository(apiClient: _apiClient);
  }

  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;
  late final ProductRepository _productRepository;

  bool _initialized = false;
  OperatingMode _operatingMode = OperatingMode.blindAccessibility;
  ThemeMode _themeMode = ThemeMode.system;
  double _speechRate = 0.5;
  double _speechPitch = 1.0;
  String _speechLanguage = 'en-IN';
  bool _voiceOutputEnabled = true;
  bool _autoSpeakScreens = true;
  bool _handsFreeVoiceControl = false;
  bool _onboardingComplete = false;

  // Authentication state (JWT stored exclusively in TokenStorage, never SharedPreferences)
  AuthStatus _authStatus = AuthStatus.unauthenticated;
  String? _authError;
  String? _accessToken;
  UserProfile? _currentUser;

  HealthStatus? _backendHealth;
  String? _backendError;
  bool _checkingBackend = false;

  // Phase 2/3 shopping & voice demonstration state
  final List<CartItem> _cartItems = [];
  ShoppingPlan _activePlan;
  final List<DemoOrder> _orders;
  final List<String> _recentSessions = [
    'Chair, table and lamp under ₹10,000',
    'Talking kitchen scale & USB-C cables',
  ];
  final List<VoiceMessage> _conversationHistory = [
    VoiceMessage(
      id: 'init-1',
      isUser: false,
      text:
          'Hello! Welcome to VoiceMart. Speak or type what you need — I will show matching products, ratings, and my top recommendation while describing them aloud.',
      timestamp: DateTime(2026, 12, 15, 10, 0),
    ),
  ];
  String _lastAssistantResponse =
      'Welcome to VoiceMart AI. Tap Start Voice Shopping or Speak Command to begin.';
  String _searchQuery = '';
  String _selectedCategory = 'All';
  VoiceSessionContext _voiceContext = const VoiceSessionContext();

  // Phase 6 live catalog state (falls back explicitly to DemoCatalog when offline)
  List<CategoryModel> _categories = const [];
  List<Product> _featuredProducts = const [];
  List<Product> _catalogProducts = const [];
  int _catalogTotal = 0;
  int _catalogPage = 1;
  int _catalogTotalPages = 1;
  bool _hasMoreProducts = false;
  bool _isLoadingCatalog = false;
  bool _isLoadingMoreCatalog = false;
  String? _catalogError;
  bool _usingDemoCatalogFallback = false;
  String? _selectedCategoryId;
  String _searchSortBy = 'created_at';
  String _searchSortOrder = 'desc';
  bool _inStockOnly = false;
  double? _minPriceFilter;
  double? _maxPriceFilter;
  bool _homeCatalogLoaded = false;

  // Phase 7 authenticated Gemini assistant session state
  String? _assistantSessionId;
  bool _isProcessingAssistant = false;
  bool _usingAssistantFallback = false;
  String? _assistantError;
  List<Product> _assistantProducts = const [];
  AssistantChatResponse? _lastAssistantPayload;

  // Phase 9 persistent Cart & Orders state
  double? _backendCartSubtotal;
  double _cartDiscount = 0;
  double? _backendCartTotal;
  bool _isLoadingCart = false;
  bool _isCheckingOut = false;
  bool _isLoadingOrders = false;
  String? _cartError;
  String? _checkoutError;
  bool _usingDemoCartFallback = false;
  bool _usingDemoOrdersFallback = false;

  // Phase 10 RAG & Personalized Recommendations state
  List<RecommendedProductItem> _personalizedRecommendations = const [];
  List<RecommendedProductItem> _activeRecommendations = const [];
  int _activeRecommendationIndex = 0;
  String? _recommendationExplanationText;
  String _recommendationRetrievalSource = 'local_fallback';
  bool _isLoadingRecommendations = false;
  RecommendationPreferencesModel? _recommendationPrefs;
  ProductExplanation? _currentProductExplanation;
  List<Product> _similarProducts = const [];
  bool _isLoadingProductInsights = false;

  // Phase 11 Real-Time Product Intelligence, Price History & Comparison state
  ProductIntelligence? _currentProductIntelligence;
  ProductPriceHistory? _currentPriceHistory;
  final List<Product> _comparisonBasket = [];
  ProductComparisonMatrix? _comparisonMatrix;
  bool _isLoadingComparison = false;
  String? _comparisonError;

  bool get initialized => _initialized;
  OperatingMode get operatingMode => _operatingMode;
  bool get isBlindMode => _operatingMode == OperatingMode.blindAccessibility;
  ThemeMode get themeMode => _themeMode;
  double get speechRate => _speechRate;
  double get speechPitch => _speechPitch;
  String get speechLanguage => _speechLanguage;
  bool get voiceOutputEnabled => _voiceOutputEnabled;
  bool get autoSpeakScreens => _autoSpeakScreens;
  bool get handsFreeVoiceControl => _handsFreeVoiceControl;
  bool get onboardingComplete => _onboardingComplete;
  VoiceSessionContext get voiceContext => _voiceContext;

  AuthStatus get authStatus => _authStatus;
  String? get authError => _authError;
  bool get isAuthenticating => _authStatus == AuthStatus.authenticating;
  bool get isAuthenticated =>
      _authStatus == AuthStatus.authenticated && _currentUser != null;
  bool get isSignedIn => isAuthenticated;
  UserProfile? get currentUser => _currentUser;
  String? get userName => _currentUser?.fullName;
  String? get userEmail => _currentUser?.email;
  String? get userPhone => _currentUser?.phoneNumber;

  HealthStatus? get backendHealth => _backendHealth;
  String? get backendError => _backendError;
  bool get checkingBackend => _checkingBackend;

  List<CartItem> get cartItems => List.unmodifiable(_cartItems);
  int get cartCount =>
      _cartItems.fold<int>(0, (sum, item) => sum + item.quantity);
  double get cartDiscount => _cartDiscount;
  double get cartSubtotal =>
      _backendCartSubtotal ??
      _cartItems.fold<double>(0, (sum, item) => sum + item.lineTotal);
  double get cartDeliveryFee => 0;
  double get cartTotal =>
      _backendCartTotal ??
      _cartItems.fold<double>(0, (sum, item) => sum + item.lineTotal);
  bool get isLoadingCart => _isLoadingCart;
  bool get isCheckingOut => _isCheckingOut;
  bool get isLoadingOrders => _isLoadingOrders;
  String? get cartError => _cartError;
  String? get checkoutError => _checkoutError;
  bool get usingDemoCartFallback => _usingDemoCartFallback || !isAuthenticated;
  bool get usingDemoOrdersFallback =>
      _usingDemoOrdersFallback || !isAuthenticated;

  List<RecommendedProductItem> get personalizedRecommendations =>
      List.unmodifiable(_personalizedRecommendations);
  List<RecommendedProductItem> get activeRecommendations =>
      List.unmodifiable(_activeRecommendations);
  int get activeRecommendationIndex => _activeRecommendationIndex;
  RecommendedProductItem? get currentRecommendation =>
      _activeRecommendations.isEmpty
          ? null
          : _activeRecommendations[_activeRecommendationIndex.clamp(
              0,
              _activeRecommendations.length - 1,
            )];
  String? get recommendationExplanationText => _recommendationExplanationText;
  String get recommendationRetrievalSource => _recommendationRetrievalSource;
  bool get isLoadingRecommendations => _isLoadingRecommendations;
  RecommendationPreferencesModel? get recommendationPreferences =>
      _recommendationPrefs;
  ProductExplanation? get currentProductExplanation =>
      _currentProductExplanation;
  List<Product> get similarProducts => List.unmodifiable(_similarProducts);
  bool get isLoadingProductInsights => _isLoadingProductInsights;

  ProductIntelligence? get currentProductIntelligence =>
      _currentProductIntelligence;
  ProductPriceHistory? get currentPriceHistory => _currentPriceHistory;
  List<Product> get comparisonBasket => List.unmodifiable(_comparisonBasket);
  ProductComparisonMatrix? get comparisonMatrix => _comparisonMatrix;
  bool get isLoadingComparison => _isLoadingComparison;
  String? get comparisonError => _comparisonError;

  ShoppingPlan get activePlan => _activePlan;
  List<DemoOrder> get orders => List.unmodifiable(_orders);
  List<String> get recentSessions => List.unmodifiable(_recentSessions);
  List<VoiceMessage> get conversationHistory =>
      List.unmodifiable(_conversationHistory);
  String get lastAssistantResponse => _lastAssistantResponse;
  String get searchQuery => _searchQuery;
  String get selectedCategory => _selectedCategory;

  List<CategoryModel> get categories => List.unmodifiable(_categories);
  List<Product> get featuredProducts => List.unmodifiable(_featuredProducts);
  List<Product> get catalogProducts => List.unmodifiable(_catalogProducts);
  int get catalogTotal => _catalogTotal;
  int get catalogPage => _catalogPage;
  int get catalogTotalPages => _catalogTotalPages;
  bool get hasMoreProducts => _hasMoreProducts;
  bool get isLoadingCatalog => _isLoadingCatalog;
  bool get isLoadingMoreCatalog => _isLoadingMoreCatalog;
  String? get catalogError => _catalogError;
  bool get usingDemoCatalogFallback => _usingDemoCatalogFallback;

  String? get assistantSessionId => _assistantSessionId;
  bool get isProcessingAssistant => _isProcessingAssistant;
  bool get usingAssistantFallback => _usingAssistantFallback;
  String? get assistantError => _assistantError;
  List<Product> get assistantProducts => List.unmodifiable(_assistantProducts);
  AssistantChatResponse? get lastAssistantPayload => _lastAssistantPayload;
  String? get selectedCategoryId => _selectedCategoryId;
  String get searchSortBy => _searchSortBy;
  String get searchSortOrder => _searchSortOrder;
  bool get inStockOnly => _inStockOnly;
  double? get minPriceFilter => _minPriceFilter;
  double? get maxPriceFilter => _maxPriceFilter;

  /// Loads persisted accessibility preferences and restores any stored JWT session.
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeStr = prefs.getString(AppConstants.prefOperatingMode);
      if (modeStr != null) {
        _operatingMode = OperatingModeLabels.fromStorage(modeStr);
      }
      final themeStr = prefs.getString(AppConstants.prefThemeMode);
      if (themeStr != null) {
        _themeMode = switch (themeStr) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
      }
      _speechRate = prefs.getDouble(AppConstants.prefSpeechRate) ?? 0.5;
      _speechPitch = prefs.getDouble(AppConstants.prefSpeechPitch) ?? 1.0;
      _speechLanguage =
          prefs.getString(AppConstants.prefSpeechLanguage) ?? 'en-IN';
      _voiceOutputEnabled =
          prefs.getBool(AppConstants.prefVoiceOutputEnabled) ?? true;
      _autoSpeakScreens =
          prefs.getBool(AppConstants.prefAutoSpeak) ?? isBlindMode;
      _handsFreeVoiceControl =
          prefs.getBool(AppConstants.prefHandsFreeVoiceControl) ?? false;
      _onboardingComplete =
          prefs.getBool(AppConstants.prefOnboardingComplete) ?? false;
    } catch (_) {
      // Safe fallback in restricted/test environments.
    }

    await restoreSession();
    _initialized = true;
    notifyListeners();
  }

  /// Checks secure token storage and validates the JWT against `/api/v1/auth/me`.
  Future<bool> restoreSession() async {
    String? storedToken;
    try {
      storedToken = await _tokenStorage.readToken();
    } catch (_) {
      storedToken = null;
    }

    if (storedToken == null || storedToken.trim().isEmpty) {
      _authStatus = AuthStatus.unauthenticated;
      _accessToken = null;
      _currentUser = null;
      notifyListeners();
      return false;
    }

    _authStatus = AuthStatus.authenticating;
    _authError = null;
    notifyListeners();

    try {
      final profile = await _apiClient.getCurrentUser(storedToken);
      _accessToken = storedToken;
      _currentUser = profile;
      _authStatus = AuthStatus.authenticated;
      _onboardingComplete = true;

      if (profile.preference != null) {
        await _applyRemotePreferences(profile.preference!);
      } else {
        await loadPreferencesFromBackend();
      }
      unawaited(loadCart(silent: true));
      unawaited(loadOrders(silent: true));
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      if (error.isUnauthorized || error.isForbidden) {
        await _clearStoredAuth();
        _authStatus = AuthStatus.unauthenticated;
        // Expired or invalid saved token on cold start should return silently to Sign In.
        _authError = null;
      } else {
        // Network/server outage on startup: preserve stored token/mode without showing an error on Login.
        _authStatus = AuthStatus.unauthenticated;
        _authError = null;
      }
      notifyListeners();
      return false;
    } catch (_) {
      _authStatus = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    }
  }

  /// Registers a new user via `POST /api/v1/auth/register` and persists JWT securely.
  Future<bool> register({
    required String fullName,
    required String email,
    required String password,
    String? phoneNumber,
  }) async {
    if (_authStatus == AuthStatus.authenticating) return false;
    _authStatus = AuthStatus.authenticating;
    _authError = null;
    notifyListeners();

    try {
      final session = await _apiClient.register(
        fullName: fullName,
        email: email,
        password: password,
        phoneNumber: phoneNumber,
        operatingMode: _operatingMode.storageValue,
      );
      await _persistAuthSession(session);
      // Sync any local preferences already configured before registration.
      await syncPreferencesToBackend();
      return true;
    } on ApiException catch (error) {
      _authStatus = AuthStatus.error;
      _authError = error.message;
      notifyListeners();
      return false;
    } catch (_) {
      _authStatus = AuthStatus.error;
      _authError = 'Unable to complete registration. Please try again.';
      notifyListeners();
      return false;
    }
  }

  /// Signs in an existing user via `POST /api/v1/auth/login` and stores JWT securely.
  Future<bool> login({
    required String email,
    required String password,
  }) async {
    if (_authStatus == AuthStatus.authenticating) return false;
    _authStatus = AuthStatus.authenticating;
    _authError = null;
    notifyListeners();

    try {
      final session = await _apiClient.login(
        email: email,
        password: password,
      );
      await _persistAuthSession(session);
      if (session.user.preference != null) {
        await _applyRemotePreferences(session.user.preference!);
      } else {
        await loadPreferencesFromBackend();
      }
      unawaited(loadCart(silent: true));
      unawaited(loadOrders(silent: true));
      return true;
    } on ApiException catch (error) {
      _authStatus = AuthStatus.error;
      _authError = error.message;
      notifyListeners();
      return false;
    } catch (_) {
      _authStatus = AuthStatus.error;
      _authError = 'Unable to sign in. Please try again.';
      notifyListeners();
      return false;
    }
  }

  /// Clears stored JWT and user profile while preserving local accessibility settings.
  Future<void> logout() async {
    await _clearStoredAuth();
    _authStatus = AuthStatus.unauthenticated;
    _authError = null;
    notifyListeners();
  }

  void clearAuthError() {
    if (_authError != null || _authStatus == AuthStatus.error) {
      _authError = null;
      if (_authStatus == AuthStatus.error) {
        _authStatus = AuthStatus.unauthenticated;
      }
      notifyListeners();
    }
  }

  Future<void> _persistAuthSession(AuthSession session) async {
    _accessToken = session.accessToken;
    _currentUser = session.user;
    _authStatus = AuthStatus.authenticated;
    _authError = null;
    _onboardingComplete = true;
    try {
      await _tokenStorage.saveToken(session.accessToken);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.prefOnboardingComplete, true);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _clearStoredAuth() async {
    _accessToken = null;
    _currentUser = null;
    _assistantSessionId = null;
    _cartItems.clear();
    _backendCartSubtotal = null;
    _backendCartTotal = null;
    _cartDiscount = 0;
    _cartError = null;
    _checkoutError = null;
    _orders
      ..clear()
      ..addAll(DemoOrders.initialOrders());
    _personalizedRecommendations = const [];
    _activeRecommendations = const [];
    _activeRecommendationIndex = 0;
    _recommendationPrefs = null;
    _currentProductExplanation = null;
    _similarProducts = const [];
    try {
      await _tokenStorage.clearToken();
    } catch (_) {}
  }

  Future<void> loadPreferencesFromBackend() async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;
    try {
      final dto = await _apiClient.getPreferences(token);
      await _applyRemotePreferences(dto);
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      }
    } catch (_) {}
  }

  Future<void> syncPreferencesToBackend() async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;
    try {
      final dto = await _apiClient.updatePreferences(token, {
        'operating_mode': _operatingMode.storageValue,
        'preferred_language': _speechLanguage,
        'speech_rate': _speechRate,
        'voice_feedback_enabled': _voiceOutputEnabled,
        'auto_speak_screens': _autoSpeakScreens,
        'high_contrast_enabled': isBlindMode,
        'theme_mode': _themeModeValue(_themeMode),
      });
      if (_currentUser != null) {
        _currentUser = UserProfile(
          id: _currentUser!.id,
          email: _currentUser!.email,
          fullName: _currentUser!.fullName,
          phoneNumber: _currentUser!.phoneNumber,
          isActive: _currentUser!.isActive,
          isVerified: _currentUser!.isVerified,
          preference: dto,
        );
        notifyListeners();
      }
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      }
    } catch (_) {}
  }

  Future<void> _applyRemotePreferences(UserPreferencesDto dto) async {
    _operatingMode = OperatingModeLabels.fromStorage(dto.operatingMode);
    _speechLanguage = dto.preferredLanguage;
    _speechRate = dto.speechRate.clamp(0.25, 1.0);
    _voiceOutputEnabled = dto.voiceFeedbackEnabled;
    _autoSpeakScreens = dto.autoSpeakScreens;
    _themeMode = switch (dto.themeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AppConstants.prefOperatingMode,
        _operatingMode.storageValue,
      );
      await prefs.setString(AppConstants.prefSpeechLanguage, _speechLanguage);
      await prefs.setDouble(AppConstants.prefSpeechRate, _speechRate);
      await prefs.setBool(
        AppConstants.prefVoiceOutputEnabled,
        _voiceOutputEnabled,
      );
      await prefs.setBool(AppConstants.prefAutoSpeak, _autoSpeakScreens);
      await prefs.setString(
        AppConstants.prefThemeMode,
        _themeModeValue(_themeMode),
      );
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _handleExpiredSession(String message) async {
    await _clearStoredAuth();
    _authStatus = AuthStatus.unauthenticated;
    _authError = message.toLowerCase().contains('token')
        ? 'Your session has ended. Please sign in again.'
        : message;
    notifyListeners();
  }

  String _themeModeValue(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };

  Future<void> setOperatingMode(OperatingMode mode) async {
    _operatingMode = mode;
    if (mode == OperatingMode.blindAccessibility) {
      _autoSpeakScreens = true;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefOperatingMode, mode.storageValue);
      await prefs.setBool(AppConstants.prefAutoSpeak, _autoSpeakScreens);
    } catch (_) {}
    unawaited(syncPreferencesToBackend());
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefThemeMode, _themeModeValue(mode));
    } catch (_) {}
    unawaited(syncPreferencesToBackend());
  }

  Future<void> setSpeechRate(double rate) async {
    _speechRate = rate.clamp(0.25, 1.0);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(AppConstants.prefSpeechRate, _speechRate);
    } catch (_) {}
    unawaited(syncPreferencesToBackend());
  }

  Future<void> setSpeechPitch(double pitch) async {
    _speechPitch = pitch.clamp(0.5, 2.0);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(AppConstants.prefSpeechPitch, _speechPitch);
    } catch (_) {}
  }

  Future<void> setSpeechLanguage(String languageCode) async {
    _speechLanguage = languageCode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefSpeechLanguage, languageCode);
    } catch (_) {}
    unawaited(syncPreferencesToBackend());
  }

  Future<void> setVoiceOutputEnabled(bool enabled) async {
    _voiceOutputEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.prefVoiceOutputEnabled, enabled);
    } catch (_) {}
    unawaited(syncPreferencesToBackend());
  }

  Future<void> setAutoSpeakScreens(bool enabled) async {
    _autoSpeakScreens = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.prefAutoSpeak, enabled);
    } catch (_) {}
    unawaited(syncPreferencesToBackend());
  }

  /// Toggles continuous hands-free Full Voice Control mode.
  ///
  /// When enabled, spoken output and screen summaries are turned on so the user
  /// can navigate and shop hands-free from search through checkout.
  Future<void> setHandsFreeVoiceControl(
    bool enabled, {
    bool? switchToBlindMode,
  }) async {
    _handsFreeVoiceControl = enabled;
    if (enabled) {
      _voiceOutputEnabled = true;
      _autoSpeakScreens = true;
      if (switchToBlindMode == true) {
        _operatingMode = OperatingMode.blindAccessibility;
      }
    } else if (switchToBlindMode == false) {
      _operatingMode = OperatingMode.regularShopping;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.prefHandsFreeVoiceControl, enabled);
      await prefs.setBool(
        AppConstants.prefVoiceOutputEnabled,
        _voiceOutputEnabled,
      );
      await prefs.setBool(AppConstants.prefAutoSpeak, _autoSpeakScreens);
      await prefs.setString(
        AppConstants.prefOperatingMode,
        _operatingMode.storageValue,
      );
    } catch (_) {}
    if (switchToBlindMode != null || enabled) {
      unawaited(syncPreferencesToBackend());
    }
  }

  Future<void> completeOnboarding() async {
    _onboardingComplete = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.prefOnboardingComplete, true);
    } catch (_) {}
  }

  Future<void> refreshBackendHealth() async {
    _checkingBackend = true;
    _backendError = null;
    notifyListeners();

    try {
      _backendHealth = await _apiClient.checkHealth();
    } catch (error) {
      _backendHealth = null;
      _backendError = error.toString();
    } finally {
      _checkingBackend = false;
      notifyListeners();
    }
  }

  // --- Cart Operations (PostgreSQL when authenticated, local demo fallback offline) ---

  void _applyCartSnapshot(CartSnapshot snapshot) {
    _cartItems
      ..clear()
      ..addAll(snapshot.items);
    _backendCartSubtotal = snapshot.subtotal;
    _cartDiscount = snapshot.discount;
    _backendCartTotal = snapshot.totalAmount;
    _usingDemoCartFallback = false;
    _cartError = null;
  }

  Future<void> loadCart({bool silent = false}) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;

    if (!silent) {
      _isLoadingCart = true;
      _cartError = null;
      notifyListeners();
    }

    try {
      final snapshot = await _apiClient.getCart(token);
      _applyCartSnapshot(snapshot);
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      } else if (!silent) {
        _cartError = error.message;
        _usingDemoCartFallback = true;
      }
    } catch (_) {
      if (!silent) {
        _cartError = 'Unable to sync cart from server.';
        _usingDemoCartFallback = true;
      }
    } finally {
      _isLoadingCart = false;
      notifyListeners();
    }
  }

  void addToCart(Product product, {int quantity = 1}) {
    unawaited(addToCartAsync(product, quantity: quantity));
  }

  Future<bool> addToCartAsync(Product product, {int quantity = 1}) async {
    if (quantity <= 0) return false;
    _cartError = null;
    _backendCartSubtotal = null;
    _backendCartTotal = null;

    final index = _cartItems.indexWhere((item) => item.product.id == product.id);
    if (index >= 0) {
      final current = _cartItems[index];
      _cartItems[index] =
          current.copyWith(quantity: current.quantity + quantity);
    } else {
      _cartItems.add(CartItem(product: product, quantity: quantity));
    }
    notifyListeners();

    final token = _accessToken;
    if (token == null || token.isEmpty || product.isDemoData) {
      return true;
    }

    try {
      final snapshot = await _apiClient.addCartItem(
        accessToken: token,
        productId: product.id,
        quantity: quantity,
      );
      _applyCartSnapshot(snapshot);
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      _cartError = error.message;
      await loadCart(silent: true);
      notifyListeners();
      return false;
    } catch (_) {
      return true;
    }
  }

  void updateCartQuantity(String productId, int delta) {
    unawaited(updateCartQuantityAsync(productId, delta));
  }

  Future<bool> updateCartQuantityAsync(String productId, int delta) async {
    final index = _cartItems.indexWhere((item) => item.product.id == productId);
    if (index < 0) return false;
    final current = _cartItems[index];
    final nextQty = current.quantity + delta;
    _cartError = null;
    _backendCartSubtotal = null;
    _backendCartTotal = null;

    if (nextQty <= 0) {
      _cartItems.removeAt(index);
    } else {
      _cartItems[index] = current.copyWith(quantity: nextQty);
    }
    notifyListeners();

    final token = _accessToken;
    final itemId = current.cartItemId;
    if (token == null || token.isEmpty || itemId == null || itemId.isEmpty) {
      return true;
    }

    try {
      final snapshot = nextQty <= 0
          ? await _apiClient.removeCartItem(
              accessToken: token,
              itemId: itemId,
            )
          : await _apiClient.updateCartItemQuantity(
              accessToken: token,
              itemId: itemId,
              quantity: nextQty,
            );
      _applyCartSnapshot(snapshot);
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      _cartError = error.message;
      await loadCart(silent: true);
      notifyListeners();
      return false;
    } catch (_) {
      return true;
    }
  }

  void removeFromCart(String productId) {
    unawaited(removeFromCartAsync(productId));
  }

  Future<bool> removeFromCartAsync(String productId) async {
    final index = _cartItems.indexWhere((item) => item.product.id == productId);
    if (index < 0) return false;
    final itemId = _cartItems[index].cartItemId;
    _cartError = null;
    _backendCartSubtotal = null;
    _backendCartTotal = null;
    _cartItems.removeAt(index);
    notifyListeners();

    final token = _accessToken;
    if (token == null || token.isEmpty || itemId == null || itemId.isEmpty) {
      return true;
    }

    try {
      final snapshot = await _apiClient.removeCartItem(
        accessToken: token,
        itemId: itemId,
      );
      _applyCartSnapshot(snapshot);
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      _cartError = error.message;
      await loadCart(silent: true);
      notifyListeners();
      return false;
    } catch (_) {
      return true;
    }
  }

  void clearCart() {
    _cartItems.clear();
    _backendCartSubtotal = null;
    _backendCartTotal = null;
    _cartDiscount = 0;
    notifyListeners();
    final token = _accessToken;
    if (token != null && token.isNotEmpty) {
      unawaited(_apiClient.clearCart(token).catchError((_) => CartSnapshot(
            cartId: '',
            items: const [],
            itemCount: 0,
            distinctItems: 0,
            subtotal: 0,
            discount: 0,
            totalAmount: 0,
          )));
    }
  }

  // --- Shopping Plan Operations ---

  void setActivePlan(ShoppingPlan plan) {
    _activePlan = plan;
    if (!_recentSessions.contains(plan.prompt)) {
      _recentSessions.insert(0, plan.prompt);
    }
    notifyListeners();
  }

  void resetDefaultPlan() {
    _activePlan = DemoCatalog.defaultStudySetupPlan();
    notifyListeners();
  }

  void replacePlanItem(int index, Product replacement) {
    if (index < 0 || index >= _activePlan.items.length) return;
    final updated = List<ShoppingPlanItem>.from(_activePlan.items);
    updated[index] = updated[index].copyWith(product: replacement);
    _activePlan = _activePlan.copyWith(items: updated);
    notifyListeners();
  }

  void removePlanItem(int index) {
    if (index < 0 || index >= _activePlan.items.length) return;
    final updated = List<ShoppingPlanItem>.from(_activePlan.items)..removeAt(index);
    _activePlan = _activePlan.copyWith(items: updated);
    notifyListeners();
  }

  void confirmPlanToCart() {
    for (final planItem in _activePlan.items) {
      addToCart(planItem.product);
    }
    _lastAssistantResponse =
        'Added ${_activePlan.items.length} shopping plan items totaling ${Formatters.inr(_activePlan.totalCost)} to your cart.';
    notifyListeners();
  }

  // --- Live Product Catalog Operations ---

  /// Loads categories and featured products for the home screen.
  Future<void> loadHomeCatalog({bool forceRefresh = false}) async {
    if (_isLoadingCatalog || (_homeCatalogLoaded && !forceRefresh)) return;
    _isLoadingCatalog = true;
    _catalogError = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        _productRepository.fetchCategories(),
        _productRepository.fetchFeatured(limit: 8),
      ]);
      final catResult = results[0] as CatalogResult<List<CategoryModel>>;
      final featResult = results[1] as CatalogResult<List<Product>>;

      _categories = catResult.data;
      _featuredProducts = featResult.data;
      _usingDemoCatalogFallback =
          catResult.isDemoFallback || featResult.isDemoFallback;
      _catalogError = catResult.errorMessage ?? featResult.errorMessage;
      _homeCatalogLoaded = true;
    } on ApiException catch (error) {
      _applyHomeDemoFallback(error.message);
    } catch (_) {
      _applyHomeDemoFallback('Unable to load live catalog right now.');
    } finally {
      _isLoadingCatalog = false;
      notifyListeners();
    }
  }

  void _applyHomeDemoFallback(String message) {
    _categories = DemoCatalog.categories
        .where((c) => c != 'All')
        .map(
          (name) => CategoryModel(
            id: name.toLowerCase().replaceAll(' ', '-'),
            name: name,
            slug: name.toLowerCase().replaceAll(' ', '-'),
          ),
        )
        .toList();
    _featuredProducts = DemoCatalog.featured;
    _usingDemoCatalogFallback = true;
    _catalogError = message;
  }

  /// Searches and filters products from `/api/v1/products`, with pagination and explicit offline fallback.
  Future<void> searchCatalog({
    String? query,
    String? category,
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    bool clearPriceFilters = false,
    String? sortBy,
    String? sortOrder,
    bool? inStockOnly,
    int page = 1,
    bool append = false,
  }) async {
    if (query != null) _searchQuery = query;
    if (category != null) _selectedCategory = category;
    if (categoryId != null) {
      _selectedCategoryId = categoryId.isEmpty ? null : categoryId;
    } else if (category == 'All') {
      _selectedCategoryId = null;
    }
    if (clearPriceFilters) {
      _minPriceFilter = null;
      _maxPriceFilter = null;
    } else {
      if (minPrice != null) _minPriceFilter = minPrice;
      if (maxPrice != null) _maxPriceFilter = maxPrice;
    }
    if (sortBy != null) _searchSortBy = sortBy;
    if (sortOrder != null) _searchSortOrder = sortOrder;
    if (inStockOnly != null) _inStockOnly = inStockOnly;

    if (append) {
      if (_isLoadingMoreCatalog || !_hasMoreProducts) return;
      _isLoadingMoreCatalog = true;
    } else {
      _isLoadingCatalog = true;
      _catalogError = null;
    }
    notifyListeners();

    try {
      String? effectiveCategoryId = _selectedCategoryId;
      if (effectiveCategoryId == null &&
          _selectedCategory != 'All' &&
          _categories.isNotEmpty) {
        final match = _categories.where(
          (c) => c.name.toLowerCase() == _selectedCategory.toLowerCase(),
        );
        if (match.isNotEmpty) {
          effectiveCategoryId = match.first.id;
          _selectedCategoryId = effectiveCategoryId;
        }
      }

      final result = await _productRepository.fetchProducts(
        page: page,
        pageSize: 20,
        categoryId: effectiveCategoryId,
        categoryName: _selectedCategory,
        search: _searchQuery.trim().isEmpty ? null : _searchQuery.trim(),
        minPrice: _minPriceFilter,
        maxPrice: _maxPriceFilter,
        sortBy: _searchSortBy,
        sortOrder: _searchSortOrder,
        inStock: _inStockOnly ? true : null,
      );

      final pageData = result.data;
      if (append) {
        final existingIds = _catalogProducts.map((p) => p.id).toSet();
        _catalogProducts = [
          ..._catalogProducts,
          ...pageData.items.where((p) => !existingIds.contains(p.id)),
        ];
      } else {
        _catalogProducts = pageData.items;
      }
      _catalogTotal = pageData.total;
      _catalogPage = pageData.page;
      _catalogTotalPages = pageData.totalPages;
      _hasMoreProducts = pageData.hasMore;
      _usingDemoCatalogFallback = result.isDemoFallback;
      _catalogError = result.errorMessage;
    } on ApiException catch (error) {
      _applyLocalSearchFallback(error.message);
    } catch (_) {
      _applyLocalSearchFallback('Unable to refresh catalog. Showing saved items.');
    } finally {
      _isLoadingCatalog = false;
      _isLoadingMoreCatalog = false;
      notifyListeners();
    }
  }

  void _applyLocalSearchFallback(String message) {
    final items = DemoCatalog.search(
      _searchQuery,
      category: _selectedCategory,
    ).where((p) {
      if (_minPriceFilter != null && p.effectivePriceInr < _minPriceFilter!) {
        return false;
      }
      if (_maxPriceFilter != null && p.effectivePriceInr > _maxPriceFilter!) {
        return false;
      }
      if (_inStockOnly && !p.isAvailable) {
        return false;
      }
      return true;
    }).toList();

    if (_searchSortBy == 'price') {
      items.sort((a, b) => _searchSortOrder == 'asc'
          ? a.effectivePriceInr.compareTo(b.effectivePriceInr)
          : b.effectivePriceInr.compareTo(a.effectivePriceInr));
    }

    _catalogProducts = items;
    _catalogTotal = items.length;
    _catalogPage = 1;
    _catalogTotalPages = 1;
    _hasMoreProducts = false;
    _usingDemoCatalogFallback = true;
    _catalogError = message;
  }

  /// Fetches fresh details for a live backend product by ID.
  Future<Product> loadProductDetails(Product current) async {
    try {
      final result = await _productRepository.fetchProductDetails(current);
      if (result.isDemoFallback) {
        _usingDemoCatalogFallback = true;
        _catalogError = result.errorMessage;
        notifyListeners();
      } else {
        _catalogError = null;
      }
      return result.data;
    } on ApiException catch (error) {
      _catalogError = error.message;
      notifyListeners();
      return current;
    } catch (_) {
      return current;
    }
  }

  // --- Search & Voice History Operations ---

  void setSearchFilter({String? query, String? category}) {
    if (query != null) _searchQuery = query;
    if (category != null) {
      _selectedCategory = category;
      if (category == 'All') _selectedCategoryId = null;
    }
    notifyListeners();
  }

  /// Starts a fresh Gemini assistant conversation session on the next turn.
  void startNewAssistantConversation() {
    _assistantSessionId = null;
    _assistantProducts = const [];
    _lastAssistantPayload = null;
    _assistantError = null;
    _usingAssistantFallback = false;
    _lastAssistantResponse =
        'Started a new shopping conversation. Ask what you want to find or plan.';
    notifyListeners();
  }

  /// Sends a spoken or typed shopping message to the authenticated Gemini endpoint,
  /// falling back transparently to the local parser if unauthenticated or unavailable.
  Future<ParsedVoiceCommand> submitAssistantMessage(
    String rawInput, {
    bool startNewSession = false,
  }) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return processVoiceCommand(rawInput);
    }

    if (startNewSession) {
      _assistantSessionId = null;
    }

    if (_accessToken == null || _accessToken!.isEmpty) {
      return _runLocalAssistantFallback(
        trimmed,
        reason: 'Sign in to enable full AI shopping assistance.',
        prefixNotice: false,
      );
    }

    _isProcessingAssistant = true;
    _assistantError = null;
    _usingAssistantFallback = false;
    notifyListeners();

    try {
      final response = await _apiClient.sendAssistantChat(
        accessToken: _accessToken!,
        message: trimmed,
        sessionId: _assistantSessionId,
        language: _speechLanguage,
        startNewSession: startNewSession,
      );

      _assistantSessionId = response.sessionId;
      _lastAssistantPayload = response;
      _assistantProducts = response.products;
      _usingAssistantFallback = response.metadata.isFallback;
      _assistantError = response.metadata.isFallback
          ? (response.metadata.fallbackReason ??
              'Using quick search results while assistant reconnects.')
          : null;

      if (response.metadata.structuredRecommendations.isNotEmpty) {
        _activeRecommendations = response.metadata.structuredRecommendations;
        _activeRecommendationIndex = 0;
        _recommendationExplanationText = response.message;
      }

      if (response.products.isNotEmpty) {
        _catalogProducts = response.products;
        _catalogTotal = response.products.length;
        _catalogPage = 1;
        _catalogTotalPages = 1;
        _hasMoreProducts = false;
        _usingDemoCatalogFallback = false;
        _catalogError = null;
      }

      String? budgetSummary;
      if (response.metadata.estimatedMatchedTotal != null) {
        final totalText =
            Formatters.inr(response.metadata.estimatedMatchedTotal!);
        if (response.metadata.remainingBudget != null) {
          final rem = response.metadata.remainingBudget!;
          budgetSummary = rem >= 0
              ? 'Total: $totalText • Remaining: ${Formatters.inr(rem)}'
              : 'Total: $totalText • Over budget by ${Formatters.inr(-rem)}';
        } else {
          budgetSummary = 'Estimated Total: $totalText';
        }
      }

      if (response.metadata.cartSummary != null ||
          response.intent == 'add_to_cart' ||
          response.intent == 'remove_from_cart' ||
          response.intent == 'update_cart_quantity' ||
          response.intent == 'view_cart') {
        unawaited(loadCart(silent: true));
      }

      if (response.metadata.orderData != null) {
        final created = DemoOrder.fromJson(response.metadata.orderData!);
        _orders.removeWhere((o) => o.id == created.id);
        _orders.insert(0, created);
        _cartItems.clear();
        _backendCartSubtotal = null;
        _backendCartTotal = null;
        _cartDiscount = 0;
        unawaited(loadCart(silent: true));
        unawaited(loadOrders(silent: true));
      } else if (response.metadata.orders.isNotEmpty) {
        unawaited(loadOrders(silent: true));
      }

      final hasProducts = response.products.isNotEmpty;
      final String? backendRoute = response.metadata.suggestedRoute;
      final String? actionRoute = switch (backendRoute) {
        '/cart' => AppConstants.routeCart,
        '/checkout' => AppConstants.routeCheckout,
        '/orders' => AppConstants.routeOrderHistory,
        '/order-confirmation' => AppConstants.routeOrderConfirmation,
        _ => hasProducts ? AppConstants.routeSearch : null,
      };
      final String? actionLabel = switch (actionRoute) {
        AppConstants.routeCart => 'Open Cart',
        AppConstants.routeCheckout => 'Proceed to Checkout',
        AppConstants.routeOrderHistory => 'View Order History',
        AppConstants.routeOrderConfirmation => 'View Order Confirmation',
        AppConstants.routeSearch => 'View ${response.products.length} Results',
        _ => null,
      };

      recordVoiceExchange(
        userText: trimmed,
        assistantText: response.message,
        actionLabel: actionLabel,
        actionRoute: actionRoute,
        products: response.products,
        isFallback: response.metadata.isFallback,
        sourceLabel: response.metadata.isFallback
            ? 'Offline Mode'
            : 'Smart Assistant',
        budgetSummary: budgetSummary,
      );

      return ParsedVoiceCommand(
        intent: _mapBackendIntent(response.intent),
        spokenReply: response.message,
        nextContext: _voiceContext,
        matchedProducts: response.products,
        suggestedRoute: actionRoute,
        actionLabel: actionLabel,
      );
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      }
      return _runLocalAssistantFallback(
        trimmed,
        reason: error.message,
        prefixNotice: true,
      );
    } catch (_) {
      return _runLocalAssistantFallback(
        trimmed,
        reason: 'Unable to reach the shopping assistant right now.',
        prefixNotice: true,
      );
    } finally {
      _isProcessingAssistant = false;
      notifyListeners();
    }
  }

  Future<ParsedVoiceCommand> _runLocalAssistantFallback(
    String trimmed, {
    required String reason,
    required bool prefixNotice,
  }) async {
    _usingAssistantFallback = true;
    _assistantError = reason;

    final parsed = VoiceCommandParser.parse(
      trimmed,
      activePlan: _activePlan,
      cartCount: cartCount,
      cartTotal: cartTotal,
      context: _voiceContext,
    );

    if (parsed.searchParams != null) {
      final executed = await executeVoiceCommandAsync(trimmed);
      if (prefixNotice && _conversationHistory.length >= 2) {
        final fallbackReply =
            'Assistant is offline right now. Showing quick results: ${executed.spokenReply}';
        _conversationHistory[_conversationHistory.length - 1] = VoiceMessage(
          id: _conversationHistory.last.id,
          isUser: false,
          text: fallbackReply,
          timestamp: _conversationHistory.last.timestamp,
          actionLabel: executed.actionLabel,
          actionRoute: executed.suggestedRoute,
          products: executed.matchedProducts,
          isFallback: true,
          sourceLabel: 'Offline Assistant',
        );
        _lastAssistantResponse = fallbackReply;
        notifyListeners();
        return ParsedVoiceCommand(
          intent: executed.intent,
          spokenReply: fallbackReply,
          nextContext: executed.nextContext,
          matchedProducts: executed.matchedProducts,
          searchQuery: executed.searchQuery,
          searchParams: executed.searchParams,
          suggestedRoute: executed.suggestedRoute,
          actionLabel: executed.actionLabel,
        );
      }
      return executed;
    }

    _voiceContext = parsed.nextContext;
    if (parsed.clearCartAndPlan) {
      _cartItems.clear();
      _activePlan = DemoCatalog.defaultStudySetupPlan();
      _searchQuery = '';
      _selectedCategory = 'All';
      _selectedCategoryId = null;
    } else if (parsed.updatedPlan != null) {
      _activePlan = parsed.updatedPlan!;
    }

    final replyText = (prefixNotice && parsed.intent == VoiceCommandIntent.unknown)
        ? 'Assistant is offline right now. Try a quick command like "Search for laptops" or "Open my cart".'
        : (prefixNotice
            ? 'Offline mode: ${parsed.spokenReply}'
            : parsed.spokenReply);

    recordVoiceExchange(
      userText: trimmed,
      assistantText: replyText,
      actionLabel: parsed.actionLabel,
      actionRoute: parsed.suggestedRoute,
      products: parsed.updatedPlan?.items.map((e) => e.product).toList() ??
          parsed.matchedProducts,
      isFallback: true,
      sourceLabel: 'Offline Assistant',
    );
    return ParsedVoiceCommand(
      intent: parsed.intent,
      spokenReply: replyText,
      nextContext: parsed.nextContext,
      updatedPlan: parsed.updatedPlan,
      suggestedRoute: parsed.suggestedRoute,
      actionLabel: parsed.actionLabel,
      clearCartAndPlan: parsed.clearCartAndPlan,
    );
  }

  VoiceCommandIntent _mapBackendIntent(String backendIntent) =>
      switch (backendIntent) {
        'shopping_request' => VoiceCommandIntent.createShoppingPlan,
        'product_search' => VoiceCommandIntent.searchProducts,
        'cheaper_alternatives' => VoiceCommandIntent.showCheaperAlternatives,
        'replace_item' => VoiceCommandIntent.changePlanItem,
        'budget_inquiry' || 'cart_total' => VoiceCommandIntent.tellTotal,
        'view_cart' => VoiceCommandIntent.openCart,
        'checkout' => VoiceCommandIntent.goToCheckout,
        'order_history' || 'order_status' => VoiceCommandIntent.openOrderHistory,
        'general_help' => VoiceCommandIntent.help,
        _ => VoiceCommandIntent.unknown,
      };

  /// Parses and executes a voice or text command synchronously against local state.
  ParsedVoiceCommand processVoiceCommand(String rawInput) {
    final parsed = VoiceCommandParser.parse(
      rawInput,
      activePlan: _activePlan,
      cartCount: cartCount,
      cartTotal: cartTotal,
      context: _voiceContext,
    );
    return _applyParsedCommand(rawInput, parsed);
  }

  /// Parses a voice command and executes live backend catalog searches when applicable.
  Future<ParsedVoiceCommand> executeVoiceCommandAsync(String rawInput) async {
    final parsed = VoiceCommandParser.parse(
      rawInput,
      activePlan: _activePlan,
      cartCount: cartCount,
      cartTotal: cartTotal,
      context: _voiceContext,
    );

    final params = parsed.searchParams;
    if (params == null) {
      return _applyParsedCommand(rawInput, parsed);
    }

    _voiceContext = parsed.nextContext;

    if (params.categoryKeyword != null && _categories.isEmpty) {
      await loadHomeCatalog();
    }

    String resolvedCategoryName = 'All';
    String? resolvedCategoryId;
    if (params.categoryKeyword != null) {
      final keyword = params.categoryKeyword!.toLowerCase();
      final match = _categories.where(
        (c) =>
            c.name.toLowerCase() == keyword ||
            c.slug.toLowerCase() == keyword ||
            c.name.toLowerCase().contains(keyword),
      );
      if (match.isNotEmpty) {
        resolvedCategoryName = match.first.name;
        resolvedCategoryId = match.first.id;
      } else {
        resolvedCategoryName = params.categoryKeyword!;
      }
    }

    await searchCatalog(
      query: params.query,
      category: resolvedCategoryName,
      categoryId: resolvedCategoryId ?? '',
      minPrice: params.minPrice,
      maxPrice: params.maxPrice,
      clearPriceFilters: params.minPrice == null && params.maxPrice == null,
      sortBy: params.sortBy,
      sortOrder: params.sortOrder,
      inStockOnly: params.inStock ?? false,
      page: 1,
      append: false,
    );

    final spokenSummary = _formatCatalogVoiceSummary(params);
    final updatedResult = ParsedVoiceCommand(
      intent: parsed.intent,
      spokenReply: spokenSummary,
      nextContext: parsed.nextContext,
      matchedProducts: _catalogProducts,
      searchQuery: _searchQuery,
      searchParams: params,
      suggestedRoute: AppConstants.routeSearch,
      actionLabel: _catalogProducts.isEmpty
          ? 'Open Product Search'
          : 'View ${_catalogProducts.length} Results',
    );

    recordVoiceExchange(
      userText: rawInput.trim(),
      assistantText: spokenSummary,
      actionLabel: updatedResult.actionLabel,
      actionRoute: updatedResult.suggestedRoute,
    );
    return updatedResult;
  }

  ParsedVoiceCommand _applyParsedCommand(
    String rawInput,
    ParsedVoiceCommand parsed,
  ) {
    _voiceContext = parsed.nextContext;

    if (parsed.clearCartAndPlan) {
      _cartItems.clear();
      _activePlan = DemoCatalog.defaultStudySetupPlan();
      _searchQuery = '';
      _selectedCategory = 'All';
      _selectedCategoryId = null;
    } else if (parsed.updatedPlan != null) {
      _activePlan = parsed.updatedPlan!;
      if (!_recentSessions.contains(_activePlan.prompt)) {
        _recentSessions.insert(0, _activePlan.prompt);
      }
    }

    if (parsed.searchQuery != null) {
      _searchQuery = parsed.searchQuery!;
      _selectedCategory = 'All';
      _selectedCategoryId = null;
    }

    recordVoiceExchange(
      userText: rawInput.trim(),
      assistantText: parsed.spokenReply,
      actionLabel: parsed.actionLabel,
      actionRoute: parsed.suggestedRoute,
      products: parsed.updatedPlan?.items.map((e) => e.product).toList() ??
          parsed.matchedProducts,
    );
    return parsed;
  }

  String _formatCatalogVoiceSummary(VoiceSearchParams params) {
    final subject = params.query.isNotEmpty
        ? params.query
        : (params.categoryKeyword?.toLowerCase() ?? 'products');

    if (_catalogProducts.isEmpty) {
      final budgetText = params.maxPrice != null
          ? ' under ${Formatters.inr(params.maxPrice!)}'
          : '';
      return 'Found 0 $subject$budgetText. Try a broader search or adjust your price limit.';
    }

    final countLabel = _catalogTotal == 1 ? '1 product' : '$_catalogTotal products';
    final first = _catalogProducts.first;
    final brandPrefix =
        (first.brand != null && first.brand!.trim().isNotEmpty)
            ? '${first.brand!.trim()} '
            : '';
    final priceText = first.hasDiscount
        ? 'discounted to ${Formatters.inr(first.effectivePriceInr)} from ${Formatters.inr(first.priceInr)}'
        : 'priced at ${Formatters.inr(first.effectivePriceInr)}';
    final availText = first.isAvailable
        ? 'It is currently available.'
        : 'It is currently out of stock.';
    final descSnippet = _shortSpokenDescription(first.description);
    final demoSuffix = _usingDemoCatalogFallback
        ? ' Showing local demonstration catalog offline.'
        : '';

    return 'Found $countLabel for $subject. The first product is $brandPrefix${first.name}, $priceText. $availText$descSnippet$demoSuffix Ask for more details or open results to explore.';
  }

  String _shortSpokenDescription(String description) {
    final trimmed = description.trim();
    if (trimmed.isEmpty) return '';
    final dotIndex = trimmed.indexOf('.');
    if (dotIndex > 0 && dotIndex <= 110) {
      return ' ${trimmed.substring(0, dotIndex + 1)}';
    }
    if (trimmed.length <= 110) return ' $trimmed';
    return ' ${trimmed.substring(0, 107).trimRight()}...';
  }

  void recordVoiceExchange({
    required String userText,
    required String assistantText,
    String? actionLabel,
    String? actionRoute,
    ShoppingPlan? newPlan,
    List<Product> products = const [],
    bool isFallback = false,
    String? sourceLabel,
    String? budgetSummary,
  }) {
    final now = DateTime.now();
    _conversationHistory.add(
      VoiceMessage(
        id: 'u-${now.microsecondsSinceEpoch}',
        isUser: true,
        text: userText,
        timestamp: now,
      ),
    );
    _conversationHistory.add(
      VoiceMessage(
        id: 'a-${now.microsecondsSinceEpoch + 1}',
        isUser: false,
        text: assistantText,
        timestamp: now,
        actionLabel: actionLabel,
        actionRoute: actionRoute,
        products: products,
        isFallback: isFallback,
        sourceLabel: sourceLabel,
        budgetSummary: budgetSummary,
      ),
    );
    _lastAssistantResponse = assistantText;
    if (newPlan != null) {
      _activePlan = newPlan;
      if (!_recentSessions.contains(newPlan.prompt)) {
        _recentSessions.insert(0, newPlan.prompt);
      }
    }
    notifyListeners();
  }

  // --- Checkout & Orders (PostgreSQL when authenticated, demo fallback offline) ---

  Future<void> loadOrders({bool silent = false}) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;

    if (!silent) {
      _isLoadingOrders = true;
      _checkoutError = null;
      notifyListeners();
    }

    try {
      final fetched = await _apiClient.getOrders(token);
      _orders
        ..clear()
        ..addAll(fetched);
      _usingDemoOrdersFallback = false;
      _checkoutError = null;
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      } else if (!silent) {
        _checkoutError = error.message;
        _usingDemoOrdersFallback = true;
      }
    } catch (_) {
      if (!silent) {
        _checkoutError = 'Unable to load order history from server.';
        _usingDemoOrdersFallback = true;
      }
    } finally {
      _isLoadingOrders = false;
      notifyListeners();
    }
  }

  Future<DemoOrder?> checkoutOrder({
    required String recipientName,
    required String phoneNumber,
    required String deliveryAddress,
    required PaymentMethod paymentMethod,
    String? idempotencyKey,
    bool simulatePaymentFailure = false,
  }) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) {
      return placeDemoOrder(
        recipientName: recipientName,
        phoneNumber: phoneNumber,
        deliveryAddress: deliveryAddress,
        paymentMethod: paymentMethod,
      );
    }

    _isCheckingOut = true;
    _checkoutError = null;
    notifyListeners();

    try {
      final created = await _apiClient.checkout(
        accessToken: token,
        deliveryAddress: deliveryAddress,
        recipientName: recipientName,
        phoneNumber: phoneNumber,
        paymentMethod: paymentMethod.apiValue,
        idempotencyKey: idempotencyKey,
        simulatePaymentFailure: simulatePaymentFailure,
      );
      _orders.removeWhere((o) => o.id == created.id);
      _orders.insert(0, created);
      _cartItems.clear();
      _backendCartSubtotal = null;
      _backendCartTotal = null;
      _cartDiscount = 0;
      _usingDemoOrdersFallback = false;
      _lastAssistantResponse =
          'Your order ${created.id} has been placed successfully for ${Formatters.inr(created.totalAmount)} using ${created.paymentMethod.displayName}.';
      return created;
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      }
      _checkoutError = error.message;
      return null;
    } catch (_) {
      _checkoutError =
          'Unable to reach checkout service. Please verify your connection.';
      return null;
    } finally {
      _isCheckingOut = false;
      notifyListeners();
    }
  }

  Future<DemoOrder?> loadOrderDetails(DemoOrder current) async {
    final token = _accessToken;
    if (token == null || token.isEmpty || current.uuid == null) return current;
    try {
      final refreshed = await _apiClient.getOrderDetails(
        accessToken: token,
        orderId: current.uuid!,
      );
      final idx = _orders.indexWhere((o) => o.uuid == refreshed.uuid);
      if (idx >= 0) {
        _orders[idx] = refreshed;
        notifyListeners();
      }
      return refreshed;
    } catch (_) {
      return current;
    }
  }

  Future<DemoOrder?> cancelBackendOrder(
    DemoOrder order, {
    String? reason,
  }) async {
    final token = _accessToken;
    if (token == null || token.isEmpty || order.uuid == null) return null;
    _checkoutError = null;
    try {
      final updated = await _apiClient.cancelOrder(
        accessToken: token,
        orderId: order.uuid!,
        reason: reason,
      );
      final idx = _orders.indexWhere((o) => o.uuid == updated.uuid);
      if (idx >= 0) {
        _orders[idx] = updated;
      }
      notifyListeners();
      return updated;
    } on ApiException catch (error) {
      _checkoutError = error.message;
      notifyListeners();
      return null;
    } catch (_) {
      _checkoutError = 'Unable to cancel order right now.';
      notifyListeners();
      return null;
    }
  }

  DemoOrder placeDemoOrder({
    required String recipientName,
    required String phoneNumber,
    required String deliveryAddress,
    required PaymentMethod paymentMethod,
  }) {
    final orderId = 'VM-DEMO-${1043 + _orders.length}';
    final order = DemoOrder(
      id: orderId,
      items: List<CartItem>.from(_cartItems),
      totalAmount: cartTotal,
      paymentMethod: paymentMethod,
      recipientName: recipientName.trim(),
      phoneNumber: phoneNumber.trim(),
      deliveryAddress: deliveryAddress.trim(),
      status: paymentMethod == PaymentMethod.simulatedOnlinePayment
          ? 'Paid (Simulated Demo)'
          : 'Confirmed (Cash on Delivery Demo)',
      createdAt: DateTime.now(),
    );
    _orders.insert(0, order);
    _cartItems.clear();
    _lastAssistantResponse =
        'Order $orderId confirmed for ${Formatters.inr(order.totalAmount)} using ${paymentMethod.displayName}.';
    notifyListeners();
    return order;
  }

  // --- Phase 10: Intelligent Recommendations, Explanations & Personalization ---

  Future<void> loadPersonalizedRecommendations({bool silent = true}) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) {
      _personalizedRecommendations = DemoCatalog.products
          .where((p) => p.isRecommended && p.isAvailable)
          .take(4)
          .map(
            (p) => RecommendedProductItem(
              product: p,
              matchReason: 'Featured local demonstration pick.',
              confidence: 'medium',
            ),
          )
          .toList();
      _recommendationRetrievalSource = 'local_fallback';
      if (!silent) notifyListeners();
      return;
    }

    if (!silent) {
      _isLoadingRecommendations = true;
      notifyListeners();
    }
    try {
      final result = await _apiClient.getRecommendations(
        accessToken: token,
        limit: 6,
      );
      _personalizedRecommendations = result.items;
      if (_activeRecommendations.isEmpty && result.items.isNotEmpty) {
        _activeRecommendations = result.items;
        _activeRecommendationIndex = 0;
      }
      _recommendationExplanationText = result.explanation;
      _recommendationRetrievalSource = result.retrievalSource;
    } on ApiException catch (error) {
      if (error.isUnauthorized && !silent) {
        await _handleExpiredSession(error.message);
      }
    } catch (_) {
      // Keep non-fatal fallback recommendations when offline or unmocked.
    } finally {
      _isLoadingRecommendations = false;
      notifyListeners();
    }
  }

  Future<RecommendationFeedResult?> searchRagRecommendations({
    required String query,
    double? budget,
    String? categoryName,
    int limit = 5,
  }) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return null;

    _isLoadingRecommendations = true;
    notifyListeners();
    try {
      final result = await _apiClient.searchRecommendations(
        accessToken: token,
        query: query,
        budget: budget,
        categoryName: categoryName,
        limit: limit,
      );
      _activeRecommendations = result.items;
      _activeRecommendationIndex = 0;
      _recommendationExplanationText = result.explanation;
      _recommendationRetrievalSource = result.retrievalSource;
      return result;
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _handleExpiredSession(error.message);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _isLoadingRecommendations = false;
      notifyListeners();
    }
  }

  Future<void> loadProductInsights(Product product, {String? query}) async {
    _isLoadingProductInsights = true;
    _currentProductExplanation = null;
    _similarProducts = const [];
    _currentProductIntelligence = null;
    _currentPriceHistory = null;
    notifyListeners();

    final token = _accessToken;
    if (product.isDemoData) {
      final fallbackSimilar = DemoCatalog.products
          .where((p) => p.category == product.category && p.id != product.id)
          .take(3)
          .toList();
      _currentProductExplanation = ProductExplanation(
        productId: product.id,
        productName: product.name,
        currentPriceInr: product.effectivePriceInr,
        availability: product.availability,
        whyRecommended:
            '${product.name} is priced at ${Formatters.inr(product.effectivePriceInr)} (${product.availability}). ${product.description}',
        relevantSpecifications: product.specifications,
        missingSpecifications: product.specifications.isEmpty
            ? const ['Detailed technical specifications']
            : const [],
        alternatives: fallbackSimilar,
      );
      _currentProductIntelligence = _buildLocalFallbackIntelligence(product);
      _currentPriceHistory = _buildLocalFallbackPriceHistory(product);
      _similarProducts = fallbackSimilar;
      _isLoadingProductInsights = false;
      notifyListeners();
      return;
    }

    try {
      try {
        _currentProductIntelligence = await _apiClient.getProductIntelligence(
          productId: product.id,
          accessToken: token,
        );
      } catch (_) {}
      try {
        _currentPriceHistory = await _apiClient.getProductPriceHistory(
          productId: product.id,
          accessToken: token,
        );
      } catch (_) {}

      if (token != null && token.isNotEmpty) {
        final exp = await _apiClient.getProductExplanation(
          accessToken: token,
          productId: product.id,
          query: query,
        );
        _currentProductExplanation = exp;
        try {
          _similarProducts = await _apiClient.getSimilarProducts(
            accessToken: token,
            productId: product.id,
            limit: 3,
          );
        } catch (_) {
          _similarProducts = exp.alternatives;
        }
      }
    } catch (_) {
      _similarProducts = const [];
    } finally {
      _isLoadingProductInsights = false;
      notifyListeners();
    }
  }

  ProductIntelligence _buildLocalFallbackIntelligence(Product product) {
    final missing = product.specifications.isEmpty
        ? const ['Dimensions', 'Material', 'Warranty']
        : const <String>[];
    return ProductIntelligence(
      productId: product.id,
      sku: product.id,
      name: product.name,
      brand: product.brand,
      category: product.category,
      price: product.priceInr.toDouble(),
      effectivePrice: product.effectivePriceInr.toDouble(),
      discountPrice:
          product.hasDiscount ? product.effectivePriceInr.toDouble() : null,
      availabilityStatus: product.isAvailable ? 'in_stock' : 'out_of_stock',
      stockQuantity: product.isAvailable ? 1 : 0,
      sourceProvenance: 'local_demonstration_catalog',
      specifications: product.specifications,
      missingSpecifications: missing,
      completenessScore: product.specifications.isEmpty ? 0.0 : 0.75,
      features: product.features,
      knownLimitations: missing.isNotEmpty
          ? const ['Some detailed specifications are unavailable offline.']
          : const [],
      freshness: const PriceFreshnessInfo(
        status: 'unverified',
        isFresh: false,
        isLiveClaimAllowed: false,
        ttlMinutes: 1440,
        notice: 'Local demonstration price shown; connect to backend for live observations.',
      ),
      reviewSummary: ProductReviewSummaryModel(
        productId: product.id,
        hasVerifiedReviews: false,
        dataStatus: 'unavailable',
        notice: 'No verified customer review analytics available locally.',
      ),
    );
  }

  ProductPriceHistory _buildLocalFallbackPriceHistory(Product product) {
    return ProductPriceHistory(
      productId: product.id,
      productName: product.name,
      currentPrice: product.priceInr.toDouble(),
      effectivePrice: product.effectivePriceInr.toDouble(),
      discountAmount: product.hasDiscount
          ? (product.priceInr - product.effectivePriceInr).toDouble()
          : null,
      availabilityStatus: product.isAvailable ? 'in_stock' : 'out_of_stock',
      freshness: const PriceFreshnessInfo(
        status: 'unverified',
        isFresh: false,
        isLiveClaimAllowed: false,
        ttlMinutes: 1440,
        notice: 'Local demonstration price shown; connect to backend for live observations.',
      ),
    );
  }

  bool isInComparisonBasket(String productId) =>
      _comparisonBasket.any((p) => p.id == productId);

  bool toggleCompareProduct(Product product) {
    final existingIdx =
        _comparisonBasket.indexWhere((item) => item.id == product.id);
    if (existingIdx >= 0) {
      _comparisonBasket.removeAt(existingIdx);
      notifyListeners();
      return false;
    }
    if (_comparisonBasket.length >= 5) {
      _comparisonBasket.removeAt(0);
    }
    _comparisonBasket.add(product);
    notifyListeners();
    return true;
  }

  void clearComparisonBasket() {
    _comparisonBasket.clear();
    _comparisonMatrix = null;
    _comparisonError = null;
    notifyListeners();
  }

  Future<ProductComparisonMatrix?> runProductComparison({double? budget}) async {
    if (_comparisonBasket.length < 2) {
      _comparisonError = 'Select at least 2 products to compare side by side.';
      notifyListeners();
      return null;
    }

    _isLoadingComparison = true;
    _comparisonError = null;
    notifyListeners();

    final hasDemo = _comparisonBasket.any((p) => p.isDemoData);
    if (hasDemo) {
      _comparisonMatrix = _buildLocalComparisonMatrix(budget: budget);
      _isLoadingComparison = false;
      notifyListeners();
      return _comparisonMatrix;
    }

    try {
      final matrix = await _apiClient.compareProducts(
        productIds: _comparisonBasket.map((p) => p.id).toList(),
        budget: budget,
        accessToken: _accessToken,
      );
      _comparisonMatrix = matrix;
      return matrix;
    } on ApiException catch (err) {
      _comparisonError = err.message;
      return null;
    } catch (_) {
      _comparisonMatrix = _buildLocalComparisonMatrix(budget: budget);
      return _comparisonMatrix;
    } finally {
      _isLoadingComparison = false;
      notifyListeners();
    }
  }

  ProductComparisonMatrix _buildLocalComparisonMatrix({double? budget}) {
    final specKeys = <String>[];
    final entries = _comparisonBasket.map((p) {
      for (final k in p.specifications.keys) {
        if (!specKeys.contains(k)) specKeys.add(k);
      }
      final eff = p.effectivePriceInr.toDouble();
      return ProductCompareEntryModel(
        productId: p.id,
        sku: p.id,
        name: p.name,
        brand: p.brand,
        category: p.category,
        price: p.priceInr.toDouble(),
        effectivePrice: eff,
        discountSavings: p.hasDiscount ? (p.priceInr - p.effectivePriceInr).toDouble() : 0,
        availabilityStatus: p.isAvailable ? 'in_stock' : 'out_of_stock',
        stockQuantity: p.isAvailable ? 1 : 0,
        budgetFit: budget != null ? (eff <= budget ? 'within_budget' : 'over_budget') : null,
        specifications: p.specifications,
        missingSpecifications: p.specifications.isEmpty
            ? const ['Detailed specifications unavailable']
            : const [],
        features: p.features,
        knownLimitations: p.isAvailable ? const [] : const ['Out of stock'],
        freshness: const PriceFreshnessInfo(
          status: 'unverified',
          isFresh: false,
          isLiveClaimAllowed: false,
          ttlMinutes: 1440,
          notice: 'Local demonstration comparison.',
        ),
      );
    }).toList();

    final sorted = [...entries]..sort((a, b) => a.effectivePrice.compareTo(b.effectivePrice));
    return ProductComparisonMatrix(
      comparedCount: entries.length,
      budget: budget,
      specKeys: specKeys,
      entries: entries,
      bestValueProductId: sorted.isNotEmpty ? sorted.first.productId : null,
      summary: sorted.isNotEmpty
          ? 'Compared ${entries.length} products. ${sorted.first.name} starts lowest at ${Formatters.inr(sorted.first.effectivePrice.round())}.'
          : 'No products selected.',
    );
  }

  String spokenPriceHistorySummary() {
    final hist = _currentPriceHistory;
    if (hist == null) {
      return 'No price observation history loaded for this product.';
    }
    final prev = hist.previousPrice != null
        ? ' Previously ${Formatters.inr(hist.previousPrice!.round())}.'
        : '';
    return '${hist.productName}. Current price ${Formatters.inr(hist.effectivePrice.round())}.$prev '
        'Freshness status: ${hist.freshness.status}. ${hist.freshness.notice}';
  }

  String spokenComparisonSummary() {
    final matrix = _comparisonMatrix;
    if (matrix == null || matrix.entries.isEmpty) {
      return 'No comparison data loaded yet.';
    }
    final details = matrix.entries.map((e) {
      final avail = e.stockQuantity > 0 ? 'in stock' : 'out of stock';
      final missing = e.missingSpecifications.isNotEmpty
          ? ' Missing ${e.missingSpecifications.take(2).join(' and ')}.'
          : '';
      return '${e.name} at ${Formatters.inr(e.effectivePrice.round())}, $avail.$missing';
    }).join(' ');
    return '${matrix.summary} $details'.trim();
  }

  Future<void> loadRecommendationPreferences({bool silent = true}) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;
    try {
      _recommendationPrefs =
          await _apiClient.getRecommendationPreferences(token);
      notifyListeners();
    } catch (_) {
      if (!silent) notifyListeners();
    }
  }

  Future<bool> saveRecommendationPreferences({
    List<String>? preferredCategories,
    List<String>? preferredBrands,
    double? typicalBudget,
    bool clearTypicalBudget = false,
    bool? personalizationEnabled,
  }) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return false;
    try {
      _recommendationPrefs =
          await _apiClient.updateRecommendationPreferences(
        accessToken: token,
        preferredCategories: preferredCategories,
        preferredBrands: preferredBrands,
        typicalBudget: typicalBudget,
        clearTypicalBudget: clearTypicalBudget,
        personalizationEnabled: personalizationEnabled,
      );
      await loadPersonalizedRecommendations(silent: true);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> resetRecommendationPersonalization() async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return false;
    try {
      _recommendationPrefs =
          await _apiClient.resetRecommendationPreferences(token);
      await loadPersonalizedRecommendations(silent: true);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  String repeatCurrentRecommendationSpoken() {
    final item = currentRecommendation;
    if (item == null) {
      return _recommendationExplanationText ??
          'No recommendations are active right now. Ask for a recommendation to begin.';
    }
    return 'Recommendation ${_activeRecommendationIndex + 1} of ${_activeRecommendations.length}. ${item.conciseSpokenSummary}';
  }

  String nextRecommendationSpoken() {
    if (_activeRecommendations.isEmpty) {
      return 'No recommendations are available to browse.';
    }
    _activeRecommendationIndex =
        (_activeRecommendationIndex + 1) % _activeRecommendations.length;
    notifyListeners();
    return repeatCurrentRecommendationSpoken();
  }

  String previousRecommendationSpoken() {
    if (_activeRecommendations.isEmpty) {
      return 'No recommendations are available to browse.';
    }
    _activeRecommendationIndex =
        (_activeRecommendationIndex - 1 + _activeRecommendations.length) %
            _activeRecommendations.length;
    notifyListeners();
    return repeatCurrentRecommendationSpoken();
  }

  String explainCurrentRecommendationSpoken() {
    final item = currentRecommendation;
    if (item == null) {
      return 'Ask for a product recommendation first to hear an explanation.';
    }
    final specs = item.relevantSpecifications.isNotEmpty
        ? 'Verified specs: ${item.relevantSpecifications.entries.take(3).map((e) => '${e.key} ${e.value}').join(', ')}. '
        : '';
    final missing = item.missingSpecifications.isNotEmpty
        ? 'Unavailable details: ${item.missingSpecifications.join(', ')}. '
        : '';
    final limits = item.knownLimitations.isNotEmpty
        ? 'Limitations: ${item.knownLimitations.first}'
        : '';
    return '${item.product.name} at ${Formatters.inr(item.product.effectivePriceInr)}. '
        '${item.matchReason} $specs$missing$limits';
  }

  String compareActiveRecommendationsSpoken() {
    if (_activeRecommendations.length < 2) {
      return 'Need at least two recommendations to compare side by side.';
    }
    final first = _activeRecommendations[0];
    final second = _activeRecommendations[1];
    return 'Comparing top two recommendations. '
        'Option 1: ${first.product.name} at ${Formatters.inr(first.product.effectivePriceInr)} (${first.product.availability}). '
        'Option 2: ${second.product.name} at ${Formatters.inr(second.product.effectivePriceInr)} (${second.product.availability}).';
  }
}

/// InheritedNotifier exposing [AppState] across the widget tree.
class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState appState,
    required super.child,
  }) : super(notifier: appState);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }
}
