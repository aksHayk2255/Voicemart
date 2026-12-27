import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voicemart_ai/app.dart';
import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/product_repository.dart';
import 'package:voicemart_ai/core/services/token_storage.dart';
import 'package:voicemart_ai/core/services/voice_command_parser.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/data/demo_catalog.dart';
import 'package:voicemart_ai/models/product.dart';
import 'package:voicemart_ai/screens/product_details_screen.dart';
import 'package:voicemart_ai/widgets/demo_banner.dart';
import 'package:voicemart_ai/widgets/product_card.dart';

class _StubVoiceService extends VoiceService {
  final List<String> spokenMessages = [];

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
    spokenMessages.add(text);
    resetToIdle();
  }

  @override
  Future<void> stopSpeaking() async {
    resetToIdle();
  }
}

Map<String, dynamic> _sampleCategory({
  String id = 'cat-elec',
  String name = 'Electronics',
  String slug = 'electronics',
}) {
  return {
    'id': id,
    'name': name,
    'slug': slug,
    'description': '$name products',
    'image_url': null,
    'is_active': true,
    'created_at': '2026-12-16T10:00:00Z',
    'updated_at': '2026-12-16T10:00:00Z',
  };
}

Map<String, dynamic> _sampleProduct({
  required String id,
  required String name,
  String brand = 'ASUS',
  String categoryId = 'cat-elec',
  String categoryName = 'Electronics',
  String categorySlug = 'electronics',
  double price = 45999,
  double? discountPrice = 42999,
  int stockQuantity = 12,
  double? rating,
  bool isFeatured = true,
  String? imageUrl,
  String description =
      '15.6 inch tactile-friendly laptop with high-contrast keyboard and fast SSD.',
}) {
  return {
    'id': id,
    'sku': 'SKU-$id',
    'name': name,
    'brand': brand,
    'description': description,
    'price': price.toStringAsFixed(2),
    'discount_price': discountPrice?.toStringAsFixed(2),
    'currency': 'INR',
    'stock_quantity': stockQuantity,
    'image_url': imageUrl,
    'rating': rating,
    'review_count': 0,
    'is_active': true,
    'is_available': stockQuantity > 0,
    'availability_status': stockQuantity > 0 ? 'In Stock' : 'Out of Stock',
    'is_featured': isFeatured,
    'category_id': categoryId,
    'category': _sampleCategory(
      id: categoryId,
      name: categoryName,
      slug: categorySlug,
    ),
    'attributes': {
      'specifications': {'Processor': 'Ryzen 5', 'RAM': '16 GB'},
      'features': ['Matte anti-glare screen', 'High-contrast keycaps'],
      'image_key': 'laptop',
    },
    'spoken_summary': null,
    'created_at': '2026-12-16T10:00:00Z',
    'updated_at': '2026-12-16T10:00:00Z',
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 6 Product Catalog & Voice Search Integration Tests', () {
    test('1. ProductRepository fetches categories, featured, paginated list, and details',
        () async {
      final mockHttp = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/products/categories')) {
          return http.Response(
            jsonEncode([
              _sampleCategory(id: 'cat-elec', name: 'Electronics', slug: 'electronics'),
              _sampleCategory(id: 'cat-furn', name: 'Furniture', slug: 'furniture'),
            ]),
            200,
          );
        }
        if (path.endsWith('/products/featured')) {
          return http.Response(
            jsonEncode([
              _sampleProduct(id: 'p1', name: 'ASUS VivoBook 15 Laptop'),
            ]),
            200,
          );
        }
        if (path.endsWith('/products/p1')) {
          return http.Response(
            jsonEncode(
              _sampleProduct(
                id: 'p1',
                name: 'ASUS VivoBook 15 Laptop Fresh',
              ),
            ),
            200,
          );
        }
        if (path.endsWith('/products') || path.endsWith('/products/search')) {
          return http.Response(
            jsonEncode({
              'items': [
                _sampleProduct(id: 'p1', name: 'ASUS VivoBook 15 Laptop'),
              ],
              'total': 1,
              'page': 1,
              'page_size': 20,
              'total_pages': 1,
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'detail': 'Not found'}), 404);
      });

      final repo = ProductRepository(
        apiClient: ApiClient(baseUrl: 'http://test.local', httpClient: mockHttp),
      );

      final cats = await repo.fetchCategories();
      expect(cats.isDemoFallback, isFalse);
      expect(cats.data.length, 2);
      expect(cats.data.first.name, 'Electronics');

      final featured = await repo.fetchFeatured();
      expect(featured.isDemoFallback, isFalse);
      expect(featured.data.single.brand, 'ASUS');
      expect(featured.data.single.rating, isNull);

      final page = await repo.fetchProducts(search: 'laptop');
      expect(page.isDemoFallback, isFalse);
      expect(page.data.total, 1);
      expect(page.data.items.single.effectivePriceInr, 42999);

      final details = await repo.fetchProductDetails(featured.data.single);
      expect(details.data.name, 'ASUS VivoBook 15 Laptop Fresh');

      final errorRepo = ProductRepository(
        apiClient: ApiClient(
          baseUrl: 'http://test.local',
          httpClient: MockClient(
            (_) async => http.Response(
              jsonEncode({'detail': 'Internal error'}),
              500,
            ),
          ),
        ),
      );
      expect(
        () => errorRepo.fetchProducts(),
        throwsA(isA<ApiException>()),
      );
    });

    testWidgets('2. HomeScreen displays live PostgreSQL categories and featured products',
        (WidgetTester tester) async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/products/categories')) {
          return http.Response(
            jsonEncode([
              _sampleCategory(id: 'cat-elec', name: 'Electronics', slug: 'electronics'),
              _sampleCategory(id: 'cat-light', name: 'Lighting', slug: 'lighting'),
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/products/featured')) {
          return http.Response(
            jsonEncode([
              _sampleProduct(
                id: 'p-live-1',
                name: 'Live DB Ergonomic Laptop',
                brand: 'Lenovo',
                price: 49999,
                discountPrice: 44999,
              ),
            ]),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(baseUrl: 'http://test.local', httpClient: mockHttp),
        tokenStorage: InMemoryTokenStorage(),
      );
      await appState.setOperatingMode(OperatingMode.regularShopping);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeHome,
        ),
      );
      await tester.pumpAndSettle();

      expect(appState.usingDemoCatalogFallback, isFalse);
      expect(find.text('Live DB Ergonomic Laptop'), findsWidgets);
      expect(find.text('Lenovo'), findsWidgets);
      expect(find.textContaining('Demonstration Mode'), findsNothing);
    });

    testWidgets('3, 4, 5. ProductSearchScreen searches, filters by category, and sorts by price',
        (WidgetTester tester) async {
      final List<Uri> requestedUris = [];
      final mockHttp = MockClient((request) async {
        requestedUris.add(request.url);
        if (request.url.path.endsWith('/products/categories')) {
          return http.Response(
            jsonEncode([
              _sampleCategory(id: 'cat-elec', name: 'Electronics', slug: 'electronics'),
              _sampleCategory(id: 'cat-furn', name: 'Furniture', slug: 'furniture'),
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/products/featured')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/products/search')) {
          final q = request.url.queryParameters['search'] ??
              request.url.queryParameters['q'] ??
              '';
          final catId = request.url.queryParameters['category_id'];
          final sortOrder = request.url.queryParameters['sort_order'];

          List<Map<String, dynamic>> items = [
            _sampleProduct(
              id: 'p1',
              name: 'ASUS VivoBook Laptop',
              brand: 'ASUS',
              price: 45999,
              discountPrice: 42999,
            ),
            _sampleProduct(
              id: 'p2',
              name: 'Budget Student Laptop',
              brand: 'Acer',
              price: 34990,
              discountPrice: null,
            ),
          ];
          if (catId == 'cat-furn') {
            items = [
              _sampleProduct(
                id: 'p3',
                name: 'Nordic Ergonomic Chair',
                brand: 'GreenSoul',
                categoryId: 'cat-furn',
                categoryName: 'Furniture',
                categorySlug: 'furniture',
                price: 3200,
                discountPrice: null,
              ),
            ];
          } else if (q.toLowerCase().contains('laptop')) {
            if (sortOrder == 'asc') {
              items = [items[1], items[0]];
            }
          }
          return http.Response(
            jsonEncode({
              'items': items,
              'total': items.length,
              'page': 1,
              'page_size': 20,
              'total_pages': 1,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(baseUrl: 'http://test.local', httpClient: mockHttp),
        tokenStorage: InMemoryTokenStorage(),
      );
      await appState.setOperatingMode(OperatingMode.regularShopping);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeSearch,
        ),
      );
      await tester.pumpAndSettle();

      // Search
      await tester.enterText(find.byType(TextField), 'laptop');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(
        requestedUris.any(
          (u) =>
              u.queryParameters['search'] == 'laptop' ||
              u.queryParameters['q'] == 'laptop',
        ),
        isTrue,
      );
      expect(find.text('ASUS VivoBook Laptop'), findsOneWidget);

      // Sort Price: Low to High
      await tester.tap(find.text('Price: Low to High'));
      await tester.pumpAndSettle();
      expect(
        requestedUris.any(
          (u) =>
              u.queryParameters['sort_by'] == 'price' &&
              u.queryParameters['sort_order'] == 'asc',
        ),
        isTrue,
      );
      expect(appState.catalogProducts.first.name, 'Budget Student Laptop');

      // Filter by category Furniture
      await tester.tap(find.text('Furniture'));
      await tester.pumpAndSettle();
      expect(
        requestedUris.any((u) => u.queryParameters['category_id'] == 'cat-furn'),
        isTrue,
      );
      expect(find.text('Nordic Ergonomic Chair'), findsOneWidget);
    });

    testWidgets('6, 7. ProductSearchScreen renders loading indicator and empty-results reset',
        (WidgetTester tester) async {
      final completer = Completer<http.Response>();
      int callCount = 0;

      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/products/categories')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/products/featured')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/products')) {
          callCount += 1;
          if (callCount == 1) {
            return completer.future;
          }
          return http.Response(
            jsonEncode({
              'items': [],
              'total': 0,
              'page': 1,
              'page_size': 20,
              'total_pages': 1,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(baseUrl: 'http://test.local', httpClient: mockHttp),
        tokenStorage: InMemoryTokenStorage(),
      );
      await appState.setOperatingMode(OperatingMode.regularShopping);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeSearch,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(appState.isLoadingCatalog, isTrue);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(
        http.Response(
          jsonEncode({
            'items': [],
            'total': 0,
            'page': 1,
            'page_size': 20,
            'total_pages': 1,
          }),
          200,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No matching products found.'), findsOneWidget);
      expect(find.text('Reset Filters'), findsOneWidget);

      await tester.tap(find.text('Reset Filters'));
      await tester.pumpAndSettle();
      expect(callCount, greaterThanOrEqualTo(2));
    });

    testWidgets('8. Network failure explicitly falls back to DemoCatalog with DemoDataBanner',
        (WidgetTester tester) async {
      final offlineHttp = MockClient((request) async {
        throw const SocketException('Network unreachable');
      });

      final appState = AppState(
        apiClient: ApiClient(baseUrl: 'http://offline.local', httpClient: offlineHttp),
        tokenStorage: InMemoryTokenStorage(),
      );
      await appState.setOperatingMode(OperatingMode.regularShopping);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeSearch,
        ),
      );
      await tester.pumpAndSettle();

      expect(appState.usingDemoCatalogFallback, isTrue);
      expect(find.byType(DemoDataBanner), findsOneWidget);
      expect(find.textContaining('Offline Catalog'), findsOneWidget);
      expect(appState.catalogProducts, isNotEmpty);
    });

    testWidgets('9. ProductDetailsScreen handles null rating, discount pricing, out-of-stock, and API refresh',
        (WidgetTester tester) async {
      bool fetchedDetail = false;
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/products/prod-42')) {
          fetchedDetail = true;
          return http.Response(
            jsonEncode(
              _sampleProduct(
                id: 'prod-42',
                name: 'Tactile Desk Lamp Pro',
                brand: 'Philips',
                categoryId: 'cat-light',
                categoryName: 'Lighting',
                categorySlug: 'lighting',
                price: 2000,
                discountPrice: 1499,
                stockQuantity: 0,
                rating: null,
              ),
            ),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(baseUrl: 'http://test.local', httpClient: mockHttp),
        tokenStorage: InMemoryTokenStorage(),
      );
      await appState.setOperatingMode(OperatingMode.regularShopping);

      final initialProduct = Product.fromJson(
        _sampleProduct(
          id: 'prod-42',
          name: 'Tactile Desk Lamp',
          brand: 'Philips',
          price: 2000,
          discountPrice: 1500,
          stockQuantity: 5,
          rating: null,
        ),
      );

      await tester.pumpWidget(
        AppStateScope(
          appState: appState,
          child: VoiceServiceScope(
            voiceService: _StubVoiceService(),
            child: MaterialApp(
              home: ProductDetailsScreen(product: initialProduct),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(fetchedDetail, isTrue);
      expect(find.text('Tactile Desk Lamp Pro'), findsOneWidget);
      expect(find.text('Philips'), findsOneWidget);
      expect(find.text('Out of Stock'), findsOneWidget);
      expect(find.text('Currently Out of Stock'), findsOneWidget);
      expect(find.textContaining('/ 5'), findsNothing);
    });

    test('10. VoiceCommandParser parses Phase 6 catalog queries and preserves cheaper follow-up context',
        () {
      final plan = DemoCatalog.defaultStudySetupPlan();

      final laptops = VoiceCommandParser.parse(
        'Search for laptops.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
      );
      expect(laptops.intent, VoiceCommandIntent.searchProducts);
      expect(laptops.searchParams?.query, 'laptop');

      final lampBudget = VoiceCommandParser.parse(
        'Show lamps under 2000 rupees.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
      );
      expect(lampBudget.intent, VoiceCommandIntent.searchProducts);
      expect(lampBudget.searchParams?.query, 'lamp');
      expect(lampBudget.searchParams?.maxPrice, 2000);

      final electronicsBudget = VoiceCommandParser.parse(
        'Find electronics under 50000.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
      );
      expect(electronicsBudget.intent, VoiceCommandIntent.searchProducts);
      expect(electronicsBudget.searchParams?.categoryKeyword, 'Electronics');
      expect(electronicsBudget.searchParams?.maxPrice, 50000);

      final cheaperFollowUp = VoiceCommandParser.parse(
        'Show cheaper ones.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: electronicsBudget.nextContext,
      );
      expect(cheaperFollowUp.intent, VoiceCommandIntent.showCheaperAlternatives);
      expect(cheaperFollowUp.searchParams?.categoryKeyword, 'Electronics');
      expect(cheaperFollowUp.searchParams?.maxPrice, 50000);
      expect(cheaperFollowUp.searchParams?.sortBy, 'price');
      expect(cheaperFollowUp.searchParams?.sortOrder, 'asc');

      final availableChairs = VoiceCommandParser.parse(
        'Show available chairs.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
      );
      expect(availableChairs.searchParams?.query, 'chair');
      expect(availableChairs.searchParams?.inStock, isTrue);
    });

    test('11. Blind Accessibility Mode voice search queries live API and speaks concise product summary',
        () async {
      final List<Uri> captured = [];
      final mockHttp = MockClient((request) async {
        captured.add(request.url);
        if (request.url.path.endsWith('/products/categories')) {
          return http.Response(
            jsonEncode([
              _sampleCategory(id: 'cat-elec', name: 'Electronics', slug: 'electronics'),
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/products/featured')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/products/search')) {
          return http.Response(
            jsonEncode({
              'items': [
                _sampleProduct(
                  id: 'asus-1',
                  name: 'VivoBook 15 Laptop',
                  brand: 'ASUS',
                  price: 45999,
                  discountPrice: 42999,
                  stockQuantity: 8,
                  description: 'Tactile keyboard laptop for everyday work.',
                ),
              ],
              'total': 5,
              'page': 1,
              'page_size': 20,
              'total_pages': 1,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(baseUrl: 'http://test.local', httpClient: mockHttp),
        tokenStorage: InMemoryTokenStorage(),
      );
      await appState.setOperatingMode(OperatingMode.blindAccessibility);

      final parsed = await appState.executeVoiceCommandAsync(
        'Find laptops under 50000.',
      );

      expect(
        captured.any(
          (u) =>
              (u.path.endsWith('/products') ||
                  u.path.endsWith('/products/search')) &&
              (u.queryParameters['search'] == 'laptop' ||
                  u.queryParameters['q'] == 'laptop') &&
              (u.queryParameters['max_price'] ?? '').startsWith('50000'),
        ),
        isTrue,
      );
      expect(parsed.spokenReply, contains('Found 5 products'));
      expect(parsed.spokenReply, contains('ASUS'));
      expect(parsed.spokenReply, contains('VivoBook 15 Laptop'));
      expect(parsed.spokenReply, contains('currently available'));
      expect(parsed.spokenReply, contains('42,999'));
    });

    testWidgets('11b. ProductCard renders TalkBack semantics cleanly for null-rating discounted products',
        (WidgetTester tester) async {
      final product = Product.fromJson(
        _sampleProduct(
          id: 'p-sem',
          name: 'Acoustic Desk Lamp',
          brand: 'Philips',
          price: 2000,
          discountPrice: 1500,
          rating: null,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: product,
              onViewDetails: () {},
              onSelectProduct: () {},
            ),
          ),
        ),
      );

      expect(find.text('Philips'), findsOneWidget);
      expect(find.text('₹1,500'), findsOneWidget);
      expect(find.text('₹2,000'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Acoustic Desk Lamp by Philips.*')), findsOneWidget);
    });
  });
}
