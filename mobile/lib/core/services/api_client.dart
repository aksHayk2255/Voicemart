import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../models/assistant_models.dart';
import '../../models/auth_models.dart';
import '../../models/cart_item.dart';
import '../../models/catalog_intelligence_models.dart';
import '../../models/catalog_models.dart';
import '../../models/order.dart';
import '../../models/product.dart';
import '../../models/recommendation_models.dart';
import '../constants/app_constants.dart';

/// Parsed payload from `GET /api/v1/health`.
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.appName,
    required this.version,
    required this.environment,
    this.databaseConnected = false,
  });

  final String status;
  final String appName;
  final String version;
  final String environment;
  final bool databaseConnected;

  bool get isHealthy => status.toLowerCase() == 'ok';

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    return HealthStatus(
      status: json['status'] as String? ?? 'unknown',
      appName: json['app_name'] as String? ?? AppConstants.appName,
      version: json['version'] as String? ?? AppConstants.appVersion,
      environment: json['environment'] as String? ?? 'unknown',
      databaseConnected: json['database_connected'] as bool? ?? false,
    );
  }
}

/// Structured API exception mapping HTTP and transport errors to accessible messages.
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.errorCode = 'api_error',
    this.isNetworkError = false,
  });

  final String message;
  final int? statusCode;
  final String errorCode;
  final bool isNetworkError;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;

  @override
  String toString() => message;
}

/// HTTP client communicating with the VoiceMart AI FastAPI backend.
class ApiClient {
  ApiClient({
    http.Client? httpClient,
    String? baseUrl,
    this.requestTimeout = const Duration(seconds: 15),
  })  : _httpClient = httpClient ?? http.Client(),
        baseUrl = (baseUrl ?? AppConstants.apiBaseUrl).replaceAll(RegExp(r'/+$'), '');

  final http.Client _httpClient;
  final String baseUrl;
  final Duration requestTimeout;

  Future<HealthStatus> checkHealth() async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/health',
    );
    return HealthStatus.fromJson(decoded);
  }

  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String password,
    String? phoneNumber,
    String operatingMode = 'blind_accessibility',
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/auth/register',
      body: {
        'full_name': fullName.trim(),
        'email': email.trim(),
        'password': password,
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phone_number': phoneNumber.trim(),
        'operating_mode': operatingMode,
      },
    );
    return AuthSession.fromJson(decoded);
  }

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/auth/login',
      body: {
        'email': email.trim(),
        'password': password,
      },
    );
    return AuthSession.fromJson(decoded);
  }

  Future<UserProfile> getCurrentUser(String accessToken) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/auth/me',
      accessToken: accessToken,
    );
    return UserProfile.fromJson(decoded);
  }

  Future<UserPreferencesDto> getPreferences(String accessToken) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/users/me/preferences',
      accessToken: accessToken,
    );
    return UserPreferencesDto.fromJson(decoded);
  }

  Future<UserPreferencesDto> updatePreferences(
    String accessToken,
    Map<String, dynamic> payload,
  ) async {
    final decoded = await _requestJson(
      method: 'PUT',
      path: '/users/me/preferences',
      accessToken: accessToken,
      body: payload,
    );
    return UserPreferencesDto.fromJson(decoded);
  }

  // --- Product Catalog Endpoints ---

  Future<List<CategoryModel>> getCategories() async {
    final decodedList = await _requestJsonList(
      method: 'GET',
      path: '/products/categories',
    );
    return decodedList.map(CategoryModel.fromJson).toList();
  }

  Future<List<Product>> getFeaturedProducts({int limit = 8}) async {
    final decodedList = await _requestJsonList(
      method: 'GET',
      path: '/products/featured',
      queryParams: {'limit': '$limit'},
    );
    return decodedList.map(Product.fromJson).toList();
  }

  Future<ProductPage> getProducts({
    int page = 1,
    int pageSize = 20,
    String? categoryId,
    String? search,
    double? minPrice,
    double? maxPrice,
    String sortBy = 'created_at',
    String sortOrder = 'desc',
    bool? inStock,
  }) async {
    final params = <String, String>{
      'page': '$page',
      'page_size': '$pageSize',
      'sort_by': sortBy,
      'sort_order': sortOrder,
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (minPrice != null) 'min_price': minPrice.toStringAsFixed(2),
      if (maxPrice != null) 'max_price': maxPrice.toStringAsFixed(2),
      if (inStock != null) 'in_stock': '$inStock',
    };

    final decoded = await _requestJson(
      method: 'GET',
      path: '/products',
      queryParams: params,
    );
    return ProductPage.fromJson(decoded);
  }

  Future<ProductPage> searchProducts({
    required String query,
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    String sortBy = 'created_at',
    String sortOrder = 'desc',
    bool? inStock,
    int page = 1,
    int pageSize = 20,
  }) async {
    final params = <String, String>{
      'q': query.trim(),
      'page': '$page',
      'page_size': '$pageSize',
      'sort_by': sortBy,
      'sort_order': sortOrder,
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
      if (minPrice != null) 'min_price': minPrice.toStringAsFixed(2),
      if (maxPrice != null) 'max_price': maxPrice.toStringAsFixed(2),
      if (inStock != null) 'in_stock': '$inStock',
    };

    final decoded = await _requestJson(
      method: 'GET',
      path: '/products/search',
      queryParams: params,
    );
    return ProductPage.fromJson(decoded);
  }

  Future<Product> getProductDetails(String productId) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/products/$productId',
    );
    return Product.fromJson(decoded);
  }

  // --- Authenticated Gemini Assistant Endpoints ---

  Future<AssistantChatResponse> sendAssistantChat({
    required String accessToken,
    required String message,
    String? sessionId,
    String language = 'en-IN',
    bool startNewSession = false,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/assistant/chat',
      accessToken: accessToken,
      timeout: const Duration(seconds: 25),
      body: {
        'message': message.trim(),
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        'language': language,
        'start_new_session': startNewSession,
      },
    );
    return AssistantChatResponse.fromJson(decoded);
  }

  // --- Persistent Cart & Order Endpoints (Phase 9) ---

  Future<CartSnapshot> getCart(String accessToken) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/cart',
      accessToken: accessToken,
    );
    return CartSnapshot.fromJson(decoded);
  }

  Future<CartSnapshot> addCartItem({
    required String accessToken,
    required String productId,
    int quantity = 1,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/cart/items',
      accessToken: accessToken,
      body: {
        'product_id': productId,
        'quantity': quantity,
      },
    );
    return CartSnapshot.fromJson(decoded);
  }

  Future<CartSnapshot> updateCartItemQuantity({
    required String accessToken,
    required String itemId,
    required int quantity,
  }) async {
    final decoded = await _requestJson(
      method: 'PUT',
      path: '/cart/items/$itemId',
      accessToken: accessToken,
      body: {'quantity': quantity},
    );
    return CartSnapshot.fromJson(decoded);
  }

  Future<CartSnapshot> removeCartItem({
    required String accessToken,
    required String itemId,
  }) async {
    final decoded = await _requestJson(
      method: 'DELETE',
      path: '/cart/items/$itemId',
      accessToken: accessToken,
    );
    return CartSnapshot.fromJson(decoded);
  }

  Future<CartSnapshot> clearCart(String accessToken) async {
    final decoded = await _requestJson(
      method: 'DELETE',
      path: '/cart',
      accessToken: accessToken,
    );
    return CartSnapshot.fromJson(decoded);
  }

  Future<DemoOrder> checkout({
    required String accessToken,
    required String deliveryAddress,
    String? recipientName,
    String? phoneNumber,
    required String paymentMethod,
    String? idempotencyKey,
    bool simulatePaymentFailure = false,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/orders/checkout',
      accessToken: accessToken,
      timeout: const Duration(seconds: 15),
      body: {
        'delivery_address': deliveryAddress.trim(),
        if (recipientName != null && recipientName.trim().isNotEmpty)
          'recipient_name': recipientName.trim(),
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phone_number': phoneNumber.trim(),
        'payment_method': paymentMethod,
        if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
          'idempotency_key': idempotencyKey.trim(),
        'simulate_payment_failure': simulatePaymentFailure,
      },
    );
    return DemoOrder.fromJson(decoded);
  }

  Future<List<DemoOrder>> getOrders(String accessToken) async {
    final decodedList = await _requestJsonList(
      method: 'GET',
      path: '/orders',
      accessToken: accessToken,
    );
    return decodedList.map(DemoOrder.fromJson).toList();
  }

  Future<DemoOrder> getOrderDetails({
    required String accessToken,
    required String orderId,
  }) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/orders/$orderId',
      accessToken: accessToken,
    );
    return DemoOrder.fromJson(decoded);
  }

  Future<DemoOrder> cancelOrder({
    required String accessToken,
    required String orderId,
    String? reason,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/orders/$orderId/cancel',
      accessToken: accessToken,
      body: reason != null && reason.trim().isNotEmpty
          ? {'reason': reason.trim()}
          : null,
    );
    return DemoOrder.fromJson(decoded);
  }

  // --- Phase 10: Intelligent RAG Recommendations & Personalization ---

  Future<RecommendationFeedResult> getRecommendations({
    required String accessToken,
    int limit = 6,
    String? categoryId,
    double? budget,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
      if (budget != null) 'budget': budget.toStringAsFixed(2),
    };
    final decoded = await _requestJson(
      method: 'GET',
      path: '/recommendations',
      accessToken: accessToken,
      queryParams: params,
    );
    return RecommendationFeedResult.fromJson(decoded);
  }

  Future<RecommendationFeedResult> searchRecommendations({
    required String accessToken,
    required String query,
    String? categoryId,
    String? categoryName,
    double? budget,
    String? brand,
    bool inStockOnly = false,
    int limit = 5,
    bool usePersonalization = true,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/recommendations/search',
      accessToken: accessToken,
      body: {
        'query': query,
        if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
        if (categoryName != null && categoryName.isNotEmpty)
          'category_name': categoryName,
        'budget': ?budget,
        if (brand != null && brand.isNotEmpty) 'brand': brand,
        'in_stock_only': inStockOnly,
        'limit': limit,
        'use_personalization': usePersonalization,
      },
    );
    return RecommendationFeedResult.fromJson(decoded);
  }

  Future<ProductExplanation> getProductExplanation({
    required String accessToken,
    required String productId,
    String? query,
  }) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/recommendations/$productId/explanation',
      accessToken: accessToken,
      queryParams: query != null && query.trim().isNotEmpty
          ? {'query': query.trim()}
          : null,
    );
    return ProductExplanation.fromJson(decoded);
  }

  Future<List<Product>> getSimilarProducts({
    required String accessToken,
    required String productId,
    int limit = 4,
  }) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/products/$productId/similar',
      accessToken: accessToken,
      queryParams: {'limit': '$limit'},
    );
    final raw = decoded['items'];
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(Product.fromJson)
          .toList();
    }
    return const [];
  }

  Future<RecommendationPreferencesModel> getRecommendationPreferences(
    String accessToken,
  ) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/users/me/preferences/recommendations',
      accessToken: accessToken,
    );
    return RecommendationPreferencesModel.fromJson(decoded);
  }

  Future<RecommendationPreferencesModel> updateRecommendationPreferences({
    required String accessToken,
    List<String>? preferredCategories,
    List<String>? preferredBrands,
    double? typicalBudget,
    bool clearTypicalBudget = false,
    bool? personalizationEnabled,
  }) async {
    final decoded = await _requestJson(
      method: 'PUT',
      path: '/users/me/preferences/recommendations',
      accessToken: accessToken,
      body: {
        'preferred_categories': ?preferredCategories,
        'preferred_brands': ?preferredBrands,
        if (clearTypicalBudget)
          'typical_budget': null
        else
          'typical_budget': ?typicalBudget,
        'personalization_enabled': ?personalizationEnabled,
      },
    );
    return RecommendationPreferencesModel.fromJson(decoded);
  }

  Future<RecommendationPreferencesModel> resetRecommendationPreferences(
    String accessToken,
  ) async {
    final decoded = await _requestJson(
      method: 'DELETE',
      path: '/users/me/preferences/recommendations',
      accessToken: accessToken,
    );
    return RecommendationPreferencesModel.fromJson(decoded);
  }

  // --- Phase 11: Real-Time Product Intelligence, Price History & Comparison ---

  Future<ProductIntelligence> getProductIntelligence({
    required String productId,
    String? accessToken,
  }) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/products/$productId/intelligence',
      accessToken: accessToken,
    );
    return ProductIntelligence.fromJson(decoded);
  }

  Future<ProductPriceHistory> getProductPriceHistory({
    required String productId,
    String? accessToken,
  }) async {
    final decoded = await _requestJson(
      method: 'GET',
      path: '/products/$productId/price-history',
      accessToken: accessToken,
    );
    return ProductPriceHistory.fromJson(decoded);
  }

  Future<ProductComparisonMatrix> compareProducts({
    required List<String> productIds,
    double? budget,
    String? accessToken,
  }) async {
    final decoded = await _requestJson(
      method: 'POST',
      path: '/products/compare',
      accessToken: accessToken,
      body: {
        'product_ids': productIds,
        'budget': ?budget,
      },
    );
    return ProductComparisonMatrix.fromJson(decoded);
  }

  Future<Map<String, dynamic>> _requestJson({
    required String method,
    required String path,
    String? accessToken,
    Map<String, dynamic>? body,
    Map<String, String>? queryParams,
    Duration? timeout,
  }) async {
    final raw = await _sendRawRequest(
      method: method,
      path: path,
      accessToken: accessToken,
      body: body,
      queryParams: queryParams,
      timeout: timeout,
    );
    if (raw is Map<String, dynamic>) {
      return raw;
    }
    return const {};
  }

  Future<List<Map<String, dynamic>>> _requestJsonList({
    required String method,
    required String path,
    String? accessToken,
    Map<String, String>? queryParams,
  }) async {
    final raw = await _sendRawRequest(
      method: method,
      path: path,
      accessToken: accessToken,
      queryParams: queryParams,
    );
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  Future<dynamic> _sendRawRequest({
    required String method,
    required String path,
    String? accessToken,
    Map<String, dynamic>? body,
    Map<String, String>? queryParams,
    Duration? timeout,
  }) async {
    if (AppConstants.isReleaseBuild &&
        !AppConstants.isAllowedProductionUrl(baseUrl)) {
      throw const ApiException(
        message: 'Insecure or localhost API URL is blocked in release builds.',
        errorCode: 'insecure_production_url',
        isNetworkError: true,
      );
    }

    final baseUri = Uri.parse('$baseUrl$path');
    final uri = queryParams != null && queryParams.isNotEmpty
        ? baseUri.replace(queryParameters: queryParams)
        : baseUri;
    final headers = <String, String>{
      'Accept': 'application/json',
      if (uri.host.endsWith('ngrok-free.dev') ||
          uri.host.endsWith('ngrok-free.app'))
        'ngrok-skip-browser-warning': 'true',
      if (body != null) 'Content-Type': 'application/json',
      if (accessToken != null && accessToken.isNotEmpty)
        'Authorization': 'Bearer $accessToken',
    };

    final effectiveTimeout = timeout ?? requestTimeout;
    final http.Response response;
    try {
      final Future<http.Response> future = switch (method) {
        'GET' => _httpClient.get(uri, headers: headers),
        'POST' => _httpClient.post(
            uri,
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          ),
        'PUT' => _httpClient.put(
            uri,
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          ),
        'DELETE' => _httpClient.delete(uri, headers: headers),
        _ => throw ApiException(message: 'Unsupported HTTP method: $method'),
      };
      response = await future.timeout(effectiveTimeout);
    } on TimeoutException {
      throw const ApiException(
        message: 'Server request timed out. Please check your connection and try again.',
        errorCode: 'timeout',
        isNetworkError: true,
      );
    } on SocketException {
      throw const ApiException(
        message:
            'Network unavailable. Ensure the backend server is running and reachable.',
        errorCode: 'network_unavailable',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw const ApiException(
        message:
            'Unable to connect to VoiceMart AI. Please check your internet connection.',
        errorCode: 'connection_error',
        isNetworkError: true,
      );
    }

    dynamic decoded = const <String, dynamic>{};
    if (response.bodyBytes.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        // Non-JSON response body handled below via status code.
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    final errorBody =
        decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{};
    throw _mapHttpError(response.statusCode, errorBody);
  }

  ApiException _mapHttpError(int statusCode, Map<String, dynamic> body) {
    final errorObj = body['error'];
    String errorCode = 'http_$statusCode';
    String? serverMessage;
    List<dynamic>? details;

    if (errorObj is Map<String, dynamic>) {
      errorCode = errorObj['code'] as String? ?? errorCode;
      serverMessage = errorObj['message'] as String?;
      final rawDetails = errorObj['details'];
      if (rawDetails is List<dynamic>) {
        details = rawDetails;
      }
    }

    if (statusCode == 422 && details != null && details.isNotEmpty) {
      final first = details.first;
      if (first is Map<String, dynamic> && first['msg'] is String) {
        serverMessage = (first['msg'] as String).replaceFirst('Value error, ', '');
      }
    }

    final fallbackMessage = switch (statusCode) {
      400 => 'Invalid request. Please check your input.',
      401 => 'Authentication failed. Please check your credentials or sign in again.',
      403 => 'You do not have permission to perform this action.',
      404 => 'The requested resource was not found.',
      409 => 'This email is already registered.',
      422 => 'Please check the highlighted form values.',
      >= 500 => 'Server error. Please try again shortly.',
      _ => 'Unexpected server error ($statusCode).',
    };

    return ApiException(
      message: (serverMessage != null && serverMessage.trim().isNotEmpty)
          ? serverMessage
          : fallbackMessage,
      statusCode: statusCode,
      errorCode: errorCode,
    );
  }
}
