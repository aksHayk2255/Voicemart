import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voicemart_ai/app.dart';
import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/token_storage.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/models/product.dart';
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

Map<String, dynamic> _asusLaptopJson() => {
      'id': '22222222-2222-2222-2222-222222222221',
      'sku': 'VM-ELEC-001',
      'name': 'ASUS VivoBook 15 Accessible Laptop',
      'brand': 'ASUS',
      'description': 'Matte anti-glare programming laptop with 16GB RAM and 512GB SSD.',
      'price': '45999.00',
      'discount_price': '42999.00',
      'effective_price': '42999.00',
      'currency': 'INR',
      'stock_quantity': 8,
      'is_available': true,
      'availability_status': 'In Stock',
      'is_active': true,
      'is_featured': true,
      'image_url': null,
      'attributes': {
        'specifications': {'RAM': '16GB DDR4', 'Storage': '512GB SSD'},
        'features': ['Anti-glare display', 'Tactile keys'],
        'image_key': 'laptop',
      },
      'category_id': 'cat-elec',
      'category': {
        'id': 'cat-elec',
        'name': 'Electronics',
        'slug': 'electronics',
        'is_active': true,
      },
    };

Map<String, dynamic> _lenovoLaptopJson() => {
      'id': '22222222-2222-2222-2222-222222222222',
      'sku': 'VM-ELEC-002',
      'name': 'Lenovo IdeaPad Slim 3 Laptop',
      'brand': 'Lenovo',
      'description': 'Lightweight portable student laptop.',
      'price': '39999.00',
      'discount_price': null,
      'effective_price': '39999.00',
      'currency': 'INR',
      'stock_quantity': 5,
      'is_available': true,
      'availability_status': 'In Stock',
      'is_active': true,
      'is_featured': false,
      'image_url': null,
      'attributes': {
        'specifications': {'RAM': '8GB', 'Storage': '512GB SSD'},
        'features': ['Lightweight'],
        'image_key': 'laptop',
      },
      'category_id': 'cat-elec',
      'category': {
        'id': 'cat-elec',
        'name': 'Electronics',
        'slug': 'electronics',
        'is_active': true,
      },
    };

Future<(AppState, _RecordingVoiceService, List<String>)> _buildHarness({
  required String mode,
}) async {
  SharedPreferences.setMockInitialValues({
    AppConstants.prefOnboardingComplete: true,
    AppConstants.prefOperatingMode: mode,
    AppConstants.prefVoiceOutputEnabled: true,
    AppConstants.prefAutoSpeak: true,
    AppConstants.prefSpeechLanguage: 'en-IN',
  });
  final tokenStorage = InMemoryTokenStorage();
  await tokenStorage.saveToken('phase10-valid-jwt');

  final requests = <String>[];
  final cartItems = <Map<String, dynamic>>[];
  final asus = _asusLaptopJson();
  final lenovo = _lenovoLaptopJson();

  var personalizationEnabled = true;
  var prefCats = ['Electronics'];

  final client = MockClient((request) async {
    http.Response utf8Json(Object body, [int status = 200]) =>
        http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );

    final path = request.url.path;
    final method = request.method;
    requests.add('$method $path');

    if (path.endsWith('/auth/me')) {
      return utf8Json({
        'id': 'user-10',
        'full_name': 'Kiran Rao',
        'email': 'kiran@example.com',
        'role': 'customer',
      });
    }
    if (path.endsWith('/users/me/preferences')) {
      return utf8Json({
        'operating_mode': mode,
        'voice_feedback_enabled': true,
        'auto_speak_screens': true,
        'preferred_language': 'en-IN',
        'speech_rate': 0.5,
        'high_contrast_enabled': false,
        'theme_mode': 'system',
      });
    }
    if (path.endsWith('/users/me/preferences/recommendations')) {
      if (method == 'PUT') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body.containsKey('personalization_enabled')) {
          personalizationEnabled = body['personalization_enabled'] as bool;
        }
      } else if (method == 'DELETE') {
        personalizationEnabled = true;
        prefCats = [];
      }
      return utf8Json({
        'user_id': 'user-10',
        'preferred_categories': prefCats,
        'preferred_brands': ['ASUS'],
        'typical_budget': '60000.00',
        'explicit_preferences': {},
        'personalization_enabled': personalizationEnabled,
        'contextual_signals': {
          'previously_viewed_categories': ['Electronics'],
          'purchased_categories': [],
          'frequently_purchased_product_ids': [],
        },
      });
    }
    if (path.endsWith('/products/categories')) {
      return utf8Json([asus['category']]);
    }
    if (path.endsWith('/products/featured')) {
      return utf8Json([asus]);
    }
    if (path.endsWith('/products')) {
      return utf8Json(
        {'items': [asus, lenovo], 'total': 2, 'page': 1, 'page_size': 20},
      );
    }
    if (path.contains('/products/') && path.endsWith('/similar')) {
      return utf8Json({
        'source_product_id': asus['id'],
        'items': [lenovo],
        'retrieval_source': 'faiss',
      });
    }
    if (path.contains('/products/')) {
      return utf8Json(asus);
    }
    if (path.endsWith('/recommendations')) {
      return utf8Json({
        'items': [
          {
            'product': asus,
            'product_id': asus['id'],
            'product_name': asus['name'],
            'current_price': '42999.00',
            'availability': 'In Stock',
            'relevant_specifications': {'RAM': '16GB DDR4', 'Storage': '512GB SSD'},
            'missing_specifications': ['Display', 'Weight'],
            'match_reason': 'Matches your preferred category Electronics and programming needs.',
            'known_limitations': ['Detailed display brightness and weight are unavailable.'],
            'alternatives': [lenovo],
            'sources': [
              {
                'title': 'Programming Laptop Guide',
                'source': 'VoiceMart Accessibility Guide',
                'source_type': 'accessibility_guide',
                'snippet': '16GB RAM fits programming tasks.',
              }
            ],
            'confidence': 'high',
            'similarity_score': 0.89,
            'personalization_applied': true,
          },
          {
            'product': lenovo,
            'product_id': lenovo['id'],
            'product_name': lenovo['name'],
            'current_price': '39999.00',
            'availability': 'In Stock',
            'relevant_specifications': {'RAM': '8GB'},
            'missing_specifications': ['Display'],
            'match_reason': 'Affordable student laptop option.',
            'known_limitations': [],
            'alternatives': [],
            'sources': [],
            'confidence': 'medium',
            'similarity_score': 0.72,
            'personalization_applied': false,
          },
        ],
        'alternatives': [lenovo],
        'general_notices': [],
        'retrieval_source': 'faiss',
        'explanation': 'I found two laptops matching your programming requirements.',
        'explanation_source': 'deterministic_grounded',
        'personalization_used': true,
        'total': 2,
      });
    }
    if (path.contains('/recommendations/') && path.endsWith('/explanation')) {
      return utf8Json({
        'product': asus,
        'product_id': asus['id'],
        'product_name': asus['name'],
        'current_price': '42999.00',
        'availability': 'In Stock',
        'summary': asus['description'],
        'why_recommended':
            'ASUS VivoBook 15 is recommended for programming with 16GB RAM, though detailed Display and Weight specs are unavailable.',
        'relevant_specifications': {'RAM': '16GB DDR4', 'Storage': '512GB SSD'},
        'missing_specifications': ['Display', 'Weight'],
        'known_limitations': ['Detailed Display specs unavailable in catalog.'],
        'sources': [
          {
            'title': 'Programming Laptop Guide',
            'source': 'VoiceMart Accessibility Guide',
            'source_type': 'accessibility_guide',
            'snippet': 'Reliable IDE performance.',
          }
        ],
        'alternatives': [lenovo],
        'confidence': 'high',
        'explanation_source': 'deterministic_grounded',
      });
    }
    if (path.endsWith('/assistant/chat')) {
      return utf8Json({
        'session_id': 'sess-rag-10',
        'message':
            'I found two laptops matching your programming requirements. The first option costs ₹42,999, but its detailed Display specifications are unavailable.',
        'intent': 'recommendation_request',
        'requirements': {
          'intent': 'recommendation_request',
          'message': 'Suggest a laptop for programming.',
          'items': [],
        },
        'requires_clarification': false,
        'products': [asus, lenovo],
        'metadata': {
          'model': 'gemini-2.5-flash',
          'grounded_product_count': 2,
          'source': 'gemini',
          'ai_generated': true,
          'retrieval_source': 'faiss',
          'recommendations': [
            {
              'product': asus,
              'product_id': asus['id'],
              'product_name': asus['name'],
              'current_price': '42999.00',
              'availability': 'In Stock',
              'relevant_specifications': {'RAM': '16GB DDR4'},
              'missing_specifications': ['Display'],
              'known_limitations': ['No discrete GPU'],
              'reason': 'Matches programming needs under ₹60,000.',
              'confidence': 'high',
            },
            {
              'product': lenovo,
              'product_id': lenovo['id'],
              'product_name': lenovo['name'],
              'current_price': '39999.00',
              'availability': 'In Stock',
              'relevant_specifications': {'RAM': '8GB'},
              'missing_specifications': ['Weight'],
              'known_limitations': [],
              'reason': 'Lower-cost student alternative.',
              'confidence': 'medium',
            },
          ],
        },
      });
    }
    if (method == 'GET' && path.endsWith('/cart')) {
      return utf8Json({
        'id': 'cart-10',
        'user_id': 'user-10',
        'status': 'active',
        'items': cartItems,
        'summary': {
          'cart_id': 'cart-10',
          'item_count': cartItems.length,
          'distinct_items': cartItems.length,
          'subtotal': cartItems.isEmpty ? '0.00' : '42999.00',
          'discount': '0.00',
          'total_amount': cartItems.isEmpty ? '0.00' : '42999.00',
          'currency': 'INR',
          'unavailable_items': [],
        },
      });
    }
    if (method == 'POST' && path.endsWith('/cart/items')) {
      cartItems.add({
        'id': 'ci-10',
        'cart_id': 'cart-10',
        'product_id': asus['id'],
        'quantity': 1,
        'unit_price': '42999.00',
        'line_total': '42999.00',
        'product': asus,
      });
      return utf8Json({
        'id': 'cart-10',
        'user_id': 'user-10',
        'status': 'active',
        'items': cartItems,
        'summary': {
          'cart_id': 'cart-10',
          'item_count': 1,
          'distinct_items': 1,
          'subtotal': '42999.00',
          'discount': '0.00',
          'total_amount': '42999.00',
          'currency': 'INR',
          'unavailable_items': [],
        },
      });
    }
    if (path.endsWith('/orders')) {
      return utf8Json([]);
    }
    return utf8Json({'detail': 'Not found'}, 404);
  });

  final appState = AppState(
    apiClient: ApiClient(baseUrl: 'http://127.0.0.1:8000/api/v1', httpClient: client),
    tokenStorage: tokenStorage,
  );
  await appState.initialize();
  final voice = _RecordingVoiceService();
  await voice.initialize();
  return (appState, voice, requests);
}

void main() {
  group('Phase 10 Flutter RAG Recommendations, Explanations & Personalization Tests', () {
    testWidgets(
      '1. Regular Home displays personalized recommendations & reasons',
      (tester) async {
        final (appState, voice, _) = await _buildHarness(mode: 'regular_shopping');
        await appState.loadHomeCatalog(forceRefresh: true);
        await appState.loadPersonalizedRecommendations(silent: false);

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeHome,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recommended For You'), findsOneWidget);
        expect(find.textContaining('ASUS VivoBook 15 Accessible Laptop'), findsWidgets);
        expect(
          find.textContaining('Matches your preferred category Electronics'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '2. ProductDetailsScreen displays grounded explanation, missing specs, and similar products',
      (tester) async {
        final (appState, voice, requests) = await _buildHarness(mode: 'regular_shopping');
        final prod = Product.fromJson(_asusLaptopJson());

        await tester.pumpWidget(
          MaterialApp(
            home: VoiceServiceScope(
              voiceService: voice,
              child: AppStateScope(
                appState: appState,
                child: ProductDetailsScreen(product: prod),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(requests.any((r) => r.endsWith('/explanation')), isTrue);
        expect(requests.any((r) => r.endsWith('/similar')), isTrue);
        expect(find.text('Why Recommended & Specifications Check'), findsOneWidget);
        expect(find.textContaining('Unavailable details: Display, Weight'), findsOneWidget);
        expect(find.text('Similar Products'), findsOneWidget);
        expect(find.text('Lenovo IdeaPad Slim 3 Laptop'), findsOneWidget);
      },
    );

    testWidgets(
      '3. Blind Mode VoiceAssistant speaks recommendations, navigates Next/Previous/Explain/Compare, and adds to cart',
      (tester) async {
        final (appState, voice, requests) = await _buildHarness(mode: 'blind_accessibility');

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeVoiceAssistant,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField),
          'Suggest a laptop for programming.',
        );
        await tester.ensureVisible(find.byTooltip('Send'));
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();

        expect(find.text('Recommendation 1 of 2'), findsOneWidget);
        expect(
          voice.spoken.any((s) => s.contains('Display specifications are unavailable')),
          isTrue,
        );

        await tester.ensureVisible(find.text('Next'));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Recommendation 2 of 2'), findsOneWidget);

        await tester.ensureVisible(find.text('Previous'));
        await tester.tap(find.text('Previous'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Recommendation 1 of 2'));
        expect(find.text('Recommendation 1 of 2'), findsOneWidget);

        await tester.ensureVisible(find.text('Explain'));
        await tester.tap(find.text('Explain'));
        await tester.pumpAndSettle();
        expect(
          voice.spoken.any((s) => s.contains('Unavailable details: Display')),
          isTrue,
        );

        await tester.ensureVisible(find.text('Compare'));
        await tester.tap(find.text('Compare'));
        await tester.pumpAndSettle();
        expect(
          voice.spoken.any((s) => s.contains('Comparing top two recommendations')),
          isTrue,
        );

        await tester.ensureVisible(find.text('Add Recommended'));
        await tester.tap(find.text('Add Recommended'));
        await tester.pumpAndSettle();
        expect(requests.contains('POST /api/v1/cart/items'), isTrue);
        expect(appState.cartItems.length, 1);
      },
    );

    testWidgets(
      '4. SettingsScreen resets personalization preferences via backend DELETE endpoint',
      (tester) async {
        final (appState, voice, requests) = await _buildHarness(mode: 'blind_accessibility');
        await appState.loadRecommendationPreferences(silent: false);

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeSettings,
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Reset Personalization Data'),
          250.0,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Reset Personalization Data'));
        await tester.pumpAndSettle();

        expect(
          requests.contains('DELETE /api/v1/users/me/preferences/recommendations'),
          isTrue,
        );
        expect(
          voice.spoken.any((s) => s.contains('personalization preferences have been reset')),
          isTrue,
        );
      },
    );
  });
}
