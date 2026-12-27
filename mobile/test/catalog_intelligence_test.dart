import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/token_storage.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/models/product.dart';
import 'package:voicemart_ai/screens/product_comparison_screen.dart';
import 'package:voicemart_ai/screens/product_details_screen.dart';

class _RecordingVoiceService extends VoiceService {
  final List<String> spoken = [];

  @override
  Future<void> initialize({
    double speechRate = 0.5,
    double pitch = 1.0,
    String language = 'en-IN',
    bool voiceOutputEnabled = true,
  }) async {}

  @override
  Future<void> speak(
    String text, {
    BuildContext? context,
    bool preserveErrorState = false,
  }) async {
    spoken.add(text);
    resetToIdle();
  }

  @override
  Future<void> announceScreenTransition(
    BuildContext context,
    String summary, {
    required bool autoSpeakScreens,
  }) async {
    if (autoSpeakScreens && summary.trim().isNotEmpty) {
      spoken.add(summary);
    }
  }

  @override
  Future<void> stopSpeaking() async {
    resetToIdle();
  }
}

class _InMemoryTokenStorage implements TokenStorage {
  String? _token = 'jwt-phase11-token';

  @override
  Future<void> clearToken() async => _token = null;

  @override
  Future<String?> readToken() async => _token;

  @override
  Future<void> saveToken(String token) async => _token = token;
}

http.Response _utf8Json(Object body, [int statusCode = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    statusCode,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

Product _sampleProduct(String id, String name, double price) {
  return Product(
    id: id,
    name: name,
    category: 'Furniture',
    description: 'Ergonomic seating built for study sessions.',
    priceInr: price,
    imageKey: 'chair',
    stockQuantity: 6,
    specifications: const {'Material': 'Breathable Mesh', 'Warranty': '2 Years'},
    features: const ['Lumbar curve'],
    isDemoData: false,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'operating_mode': 'blind_accessibility',
      'voice_output_enabled': true,
      'auto_speak_screens': true,
    });
  });

  testWidgets(
      'ProductDetailsScreen displays data freshness, missing spec warning, price history, and blind readout',
      (tester) async {
    const productId = '11111111-1111-1111-1111-111111111111';
    final product = _sampleProduct(productId, 'ErgoMesh Study Chair', 3200);

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/products/$productId') {
        return _utf8Json({
          'id': productId,
          'sku': 'VM-CHR-01',
          'name': 'ErgoMesh Study Chair',
          'brand': 'ErgoEase',
          'description': 'Ergonomic seating built for study sessions.',
          'price': '3500.00',
          'discount_price': '3200.00',
          'effective_price': '3200.00',
          'currency': 'INR',
          'stock_quantity': 6,
          'is_available': true,
          'availability_status': 'In Stock',
          'is_active': true,
          'is_featured': true,
          'attributes': {
            'specifications': {'Material': 'Breathable Mesh'},
          },
          'category': {'id': 'cat-1', 'name': 'Furniture', 'slug': 'furniture'},
          'created_at': '2026-12-18T10:00:00Z',
          'updated_at': '2026-12-18T10:00:00Z',
        });
      }
      if (path == '/api/v1/products/$productId/intelligence') {
        return _utf8Json({
          'product_id': productId,
          'sku': 'VM-CHR-01',
          'name': 'ErgoMesh Study Chair',
          'brand': 'ErgoEase',
          'category': 'Furniture',
          'price': '3500.00',
          'effective_price': '3200.00',
          'discount_price': '3200.00',
          'availability_status': 'in_stock',
          'stock_quantity': 6,
          'source_provenance': 'partner_feed',
          'specifications': {'Material': 'Breathable Mesh'},
          'missing_specifications': ['Dimensions', 'Weight'],
          'completeness_score': 0.5,
          'features': ['Lumbar curve'],
          'known_limitations': ['Missing specification details: Dimensions, Weight'],
          'variants': [
            {
              'id': 'var-1',
              'product_id': productId,
              'sku': 'VM-CHR-01-BLK',
              'variant_name': 'Matte Black',
              'price': '3500.00',
              'discount_price': '3200.00',
              'stock_quantity': 6,
              'is_active': true,
            }
          ],
          'freshness': {
            'status': 'fresh',
            'is_fresh': true,
            'is_live_claim_allowed': true,
            'age_minutes': 5,
            'ttl_minutes': 1440,
            'notice': 'Observed 5 minute(s) ago from authorized source.',
          },
          'review_summary': {
            'product_id': productId,
            'has_verified_reviews': false,
            'data_status': 'unavailable',
            'review_count': 0,
            'notice': 'No verified customer review analytics are stored for this product.',
          },
        });
      }
      if (path == '/api/v1/products/$productId/price-history') {
        return _utf8Json({
          'product_id': productId,
          'product_name': 'ErgoMesh Study Chair',
          'current_price': '3500.00',
          'effective_price': '3200.00',
          'previous_price': '3800.00',
          'discount_amount': '300.00',
          'price_change': '-300.00',
          'availability_status': 'in_stock',
          'freshness': {
            'status': 'fresh',
            'is_fresh': true,
            'is_live_claim_allowed': true,
            'age_minutes': 5,
            'ttl_minutes': 1440,
            'notice': 'Observed 5 minute(s) ago from authorized source.',
          },
          'observations': [
            {
              'id': 'obs-1',
              'price': '3500.00',
              'previous_price': '3800.00',
              'stock_quantity': 6,
              'availability_status': 'in_stock',
              'source': 'partner_feed',
              'is_authorized_source': true,
              'observed_at': '2026-12-18T10:00:00Z',
            }
          ],
        });
      }
      return _utf8Json({});
    });

    final apiClient = ApiClient(httpClient: mockClient);
    final appState = AppState(
      apiClient: apiClient,
      tokenStorage: _InMemoryTokenStorage(),
    );
    final voice = _RecordingVoiceService();

    await tester.pumpWidget(
      AppStateScope(
        appState: appState,
        child: VoiceServiceScope(
          voiceService: voice,
          child: MaterialApp(
            home: ProductDetailsScreen(product: product),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Price Fresh'), findsOneWidget);
    expect(find.textContaining('Missing catalog specs: Dimensions, Weight'), findsOneWidget);
    expect(find.textContaining('Matte Black'), findsOneWidget);
    expect(find.text('Price History & Data Freshness'), findsOneWidget);
    expect(
      find.text('No verified customer review analytics are stored for this product.'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Read Price History Aloud'));
    await tester.tap(find.text('Read Price History Aloud'));
    await tester.pump();
    expect(
      voice.spoken.any((msg) => msg.contains('Freshness status: fresh')),
      isTrue,
    );
  });

  testWidgets('ProductComparisonScreen renders side-by-side matrix and reads aloud in Blind Mode',
      (tester) async {
    final p1 = _sampleProduct('prod-a', 'Chair Alpha', 3200);
    final p2 = _sampleProduct('prod-b', 'Chair Beta', 4500);

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/v1/products/compare') {
        return _utf8Json({
          'compared_count': 2,
          'budget': 5000,
          'currency': 'INR',
          'spec_keys': ['Material', 'Dimensions'],
          'best_value_product_id': 'prod-a',
          'summary': 'Compared 2 products. Chair Alpha offers the best available entry price at INR 3,200.',
          'entries': [
            {
              'product_id': 'prod-a',
              'sku': 'CHR-A',
              'name': 'Chair Alpha',
              'brand': 'ErgoEase',
              'category': 'Furniture',
              'price': '3500.00',
              'effective_price': '3200.00',
              'discount_savings': '300.00',
              'availability_status': 'in_stock',
              'stock_quantity': 6,
              'budget_fit': 'within_budget',
              'specifications': {'Material': 'Breathable Mesh'},
              'missing_specifications': ['Dimensions'],
              'features': ['Lumbar curve'],
              'known_limitations': ['Missing specs: Dimensions'],
              'freshness': {
                'status': 'fresh',
                'is_fresh': true,
                'is_live_claim_allowed': true,
                'ttl_minutes': 1440,
                'notice': 'Observed recently.',
              },
            },
            {
              'product_id': 'prod-b',
              'sku': 'CHR-B',
              'name': 'Chair Beta',
              'brand': 'WoodCraft',
              'category': 'Furniture',
              'price': '4500.00',
              'effective_price': '4500.00',
              'discount_savings': '0.00',
              'availability_status': 'in_stock',
              'stock_quantity': 3,
              'budget_fit': 'within_budget',
              'specifications': {'Material': 'Solid Oak', 'Dimensions': '65x60x105 cm'},
              'missing_specifications': [],
              'features': ['Cushioned'],
              'known_limitations': [],
              'freshness': {
                'status': 'stale',
                'is_fresh': false,
                'is_live_claim_allowed': false,
                'ttl_minutes': 1440,
                'notice': 'Observation is stale.',
              },
            },
          ],
        });
      }
      return _utf8Json({});
    });

    final appState = AppState(
      apiClient: ApiClient(httpClient: mockClient),
      tokenStorage: _InMemoryTokenStorage(),
    );
    appState.toggleCompareProduct(p1);
    appState.toggleCompareProduct(p2);
    final voice = _RecordingVoiceService();

    await tester.pumpWidget(
      AppStateScope(
        appState: appState,
        child: VoiceServiceScope(
          voiceService: voice,
          child: const MaterialApp(
            home: ProductComparisonScreen(budget: 5000),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Comparison Summary'), findsOneWidget);
    expect(find.text('Best Value'), findsOneWidget);
    expect(find.text('Missing in catalog'), findsOneWidget);
    expect(find.text('Price: fresh'), findsOneWidget);
    expect(find.text('Price: stale'), findsOneWidget);
    expect(
      voice.spoken.any((s) => s.contains('Chair Alpha')),
      isTrue,
    );
  });
}
