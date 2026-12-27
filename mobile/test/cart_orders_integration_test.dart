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
import 'package:voicemart_ai/models/order.dart';
import 'package:voicemart_ai/models/product.dart';
import 'package:voicemart_ai/screens/cart_screen.dart';
import 'package:voicemart_ai/screens/checkout_screen.dart';
import 'package:voicemart_ai/screens/order_details_screen.dart';
import 'package:voicemart_ai/screens/order_history_screen.dart';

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

class _FakeBackendState {
  _FakeBackendState({this.failNextPayment = false});

  bool failNextPayment;
  final List<Map<String, dynamic>> cartItems = [];
  final List<Map<String, dynamic>> orders = [];
  final List<String> recordedRequests = [];
  String? lastCheckoutIdempotencyKey;

  final Map<String, dynamic> chairProduct = {
    'id': '11111111-1111-1111-1111-111111111111',
    'sku': 'FURN-CHAIR-01',
    'name': 'ErgoComfort Study Chair',
    'brand': 'ChairCraft',
    'description': 'Breathable ergonomic chair',
    'price': '3200.00',
    'discount_price': null,
    'effective_price': '3200.00',
    'currency': 'INR',
    'stock_quantity': 12,
    'is_available': true,
    'is_active': true,
    'is_featured': true,
    'rating': 4.6,
    'review_count': 42,
    'image_url': null,
    'specifications': {'color': 'Black'},
    'category_id': 'cat-furn',
    'category': {
      'id': 'cat-furn',
      'name': 'Furniture',
      'description': 'Furniture',
      'is_active': true,
    },
  };

  void addChairToServerCart({int quantity = 1}) {
    final existingIndex = cartItems.indexWhere(
      (item) => item['product_id'] == chairProduct['id'],
    );
    if (existingIndex >= 0) {
      cartItems[existingIndex]['quantity'] += quantity;
      final q = cartItems[existingIndex]['quantity'] as int;
      cartItems[existingIndex]['line_total'] = (3200 * q).toStringAsFixed(2);
    } else {
      cartItems.add({
        'id': 'ci-chair-${cartItems.length + 1}',
        'cart_id': 'cart-user-1',
        'product_id': chairProduct['id'],
        'quantity': quantity,
        'unit_price': '3200.00',
        'line_total': (3200 * quantity).toStringAsFixed(2),
        'product': chairProduct,
      });
    }
  }

  Map<String, dynamic> buildCartPayload() {
    int count = 0;
    int total = 0;
    for (final item in cartItems) {
      final qty = item['quantity'] as int;
      count += qty;
      total += 3200 * qty;
    }
    final formatted = total.toStringAsFixed(2);
    return {
      'id': 'cart-user-1',
      'user_id': 'user-1',
      'status': 'active',
      'items': cartItems,
      'summary': {
        'cart_id': 'cart-user-1',
        'item_count': count,
        'distinct_items': cartItems.length,
        'subtotal': formatted,
        'discount': '0.00',
        'total_amount': formatted,
        'currency': 'INR',
        'unavailable_items': [],
      },
    };
  }

  MockClient buildMockClient() {
    return MockClient((request) async {
      final method = request.method;
      final path = request.url.path;
      recordedRequests.add('$method $path');

      if (path.endsWith('/auth/me')) {
        return http.Response(
          jsonEncode({
            'id': 'user-1',
            'full_name': 'Asha Verma',
            'email': 'asha@voicemart.test',
            'phone_number': '+919876543210',
            'role': 'customer',
          }),
          200,
        );
      }
      if (path.endsWith('/users/me/preferences')) {
        return http.Response(
          jsonEncode({
            'operating_mode': 'blind_accessibility',
            'voice_output_enabled': true,
            'auto_speak_screens': true,
            'preferred_language': 'en-IN',
            'speech_rate': 0.5,
            'high_contrast_enabled': false,
            'theme_mode': 'system',
          }),
          200,
        );
      }
      if (path.endsWith('/products/categories')) {
        return http.Response(jsonEncode([chairProduct['category']]), 200);
      }
      if (path.endsWith('/products/featured')) {
        return http.Response(jsonEncode([chairProduct]), 200);
      }
      if (path.endsWith('/products')) {
        return http.Response(
          jsonEncode({
            'items': [chairProduct],
            'total': 1,
            'page': 1,
            'page_size': 20,
          }),
          200,
        );
      }
      if (method == 'GET' && path.endsWith('/cart')) {
        return http.Response(jsonEncode(buildCartPayload()), 200);
      }
      if (method == 'POST' && path.endsWith('/cart/items')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        addChairToServerCart(quantity: (body['quantity'] as num?)?.toInt() ?? 1);
        return http.Response(jsonEncode(buildCartPayload()), 200);
      }
      if (method == 'PUT' && path.contains('/cart/items/')) {
        final itemId = path.split('/').last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final qty = (body['quantity'] as num).toInt();
        final idx = cartItems.indexWhere((i) => i['id'] == itemId);
        if (idx >= 0) {
          cartItems[idx]['quantity'] = qty;
          cartItems[idx]['line_total'] = (3200 * qty).toStringAsFixed(2);
        }
        return http.Response(jsonEncode(buildCartPayload()), 200);
      }
      if (method == 'DELETE' && path.contains('/cart/items/')) {
        final itemId = path.split('/').last;
        cartItems.removeWhere((i) => i['id'] == itemId);
        return http.Response(jsonEncode(buildCartPayload()), 200);
      }
      if (method == 'DELETE' && path.endsWith('/cart')) {
        cartItems.clear();
        return http.Response(jsonEncode(buildCartPayload()), 200);
      }
      if (method == 'POST' && path.endsWith('/orders/checkout')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        lastCheckoutIdempotencyKey = body['idempotency_key'] as String?;
        final paymentMethod = body['payment_method'] as String;
        if (paymentMethod == 'simulated_online_payment' && failNextPayment) {
          failNextPayment = false;
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'simulated_payment_failed',
                'message': 'Simulated online payment failed. Cart preserved.',
              },
            }),
            402,
          );
        }
        final snap = buildCartPayload();
        final orderNum = 'VM-TEST00${orders.length + 1}';
        final orderId = 'ord-uuid-${orders.length + 1}';
        final order = {
          'id': orderId,
          'order_number': orderNum,
          'subtotal': snap['summary']['subtotal'],
          'discount': snap['summary']['discount'],
          'total_amount': snap['summary']['total_amount'],
          'currency': 'INR',
          'payment_method': paymentMethod,
          'payment_status': paymentMethod == 'simulated_online_payment'
              ? 'simulated_success'
              : 'cod_pending',
          'order_status': 'confirmed',
          'status': 'confirmed',
          'delivery_address': body['delivery_address'],
          'recipient_name': body['recipient_name'] ?? 'Asha Verma',
          'phone_number': body['phone_number'] ?? '+919876543210',
          'notes': paymentMethod == 'simulated_online_payment'
              ? 'Simulated online payment (no real money charged).'
              : null,
          'created_at': '2026-12-18T14:00:00Z',
          'items': cartItems
              .map(
                (c) => {
                  'id': 'oi-${c['id']}',
                  'order_id': orderId,
                  'product_id': c['product_id'],
                  'product_name_snapshot': 'ErgoComfort Study Chair',
                  'quantity': c['quantity'],
                  'unit_price': c['unit_price'],
                  'subtotal': c['line_total'],
                },
              )
              .toList(),
        };
        orders.insert(0, order);
        cartItems.clear();
        return http.Response(jsonEncode(order), 201);
      }
      if (method == 'GET' && path.endsWith('/orders')) {
        return http.Response(jsonEncode(orders), 200);
      }
      if (method == 'GET' && path.contains('/orders/')) {
        final oid = path.split('/').last;
        final found = orders.firstWhere((o) => o['id'] == oid);
        return http.Response(jsonEncode(found), 200);
      }
      if (method == 'POST' && path.endsWith('/cancel')) {
        final segments = path.split('/');
        final oid = segments[segments.length - 2];
        final idx = orders.indexWhere((o) => o['id'] == oid);
        if (idx >= 0) {
          orders[idx] = {
            ...orders[idx],
            'order_status': 'cancelled',
            'status': 'cancelled',
          };
          return http.Response(jsonEncode(orders[idx]), 200);
        }
      }
      if (method == 'POST' && path.endsWith('/assistant/chat')) {
        return http.Response(
          jsonEncode({
            'session_id': 'sess-9',
            'message': 'You have ${orders.length} previous order(s). Opening your order history.',
            'intent': 'order_history',
            'requirements': {
              'intent': 'order_history',
              'message': 'You have orders.',
              'items': [],
            },
            'requires_clarification': false,
            'clarification_question': null,
            'products': [],
            'metadata': {
              'model': 'gemini-2.5-flash',
              'grounded_product_count': 0,
              'source': 'gemini',
              'orders': orders,
              'suggested_route': '/orders',
            },
          }),
          200,
        );
      }
      return http.Response('{"detail": "Not found"}', 404);
    });
  }
}

Future<(AppState, _RecordingVoiceService)> _createAuthenticatedAppState(
  _FakeBackendState backend,
) async {
  SharedPreferences.setMockInitialValues({
    AppConstants.prefOnboardingComplete: true,
    AppConstants.prefOperatingMode: 'blind_accessibility',
    AppConstants.prefVoiceOutputEnabled: true,
    AppConstants.prefAutoSpeak: true,
    AppConstants.prefSpeechLanguage: 'en-IN',
  });
  final tokenStorage = InMemoryTokenStorage();
  await tokenStorage.saveToken('phase9-valid-jwt');
  final apiClient = ApiClient(
    baseUrl: 'http://127.0.0.1:8000/api/v1',
    httpClient: backend.buildMockClient(),
  );
  final appState = AppState(apiClient: apiClient, tokenStorage: tokenStorage);
  await appState.initialize();
  final voice = _RecordingVoiceService();
  await voice.initialize();
  return (appState, voice);
}

void main() {
  group('Phase 9 Flutter Persistent Cart, Checkout, Order History & Voice Tests', () {
    testWidgets(
      '1. Persistent CartScreen updates quantity, deletes item, and speaks Blind Mode feedback',
      (tester) async {
        final backend = _FakeBackendState()..addChairToServerCart(quantity: 1);
        final (appState, voice) = await _createAuthenticatedAppState(backend);
        await appState.loadCart();

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeCart,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CartScreen), findsOneWidget);
        expect(find.text('ErgoComfort Study Chair'), findsOneWidget);
        expect(find.text('₹3,200'), findsWidgets);

        // Increase quantity via backend PUT /cart/items/{id}
        await tester.tap(find.byIcon(Icons.add).first);
        await tester.pumpAndSettle();

        expect(
          backend.recordedRequests.any((r) => r.startsWith('PUT /api/v1/cart/items/')),
          isTrue,
        );
        expect(find.text('₹6,400'), findsWidgets);
        expect(
          voice.spoken.any((s) => s.contains('quantity 2') && s.contains('6,400')),
          isTrue,
        );

        // Remove item via backend DELETE /cart/items/{id}
        await tester.tap(find.text('Remove').first);
        await tester.pumpAndSettle();

        expect(
          backend.recordedRequests.any((r) => r.startsWith('DELETE /api/v1/cart/items/')),
          isTrue,
        );
        expect(appState.cartItems, isEmpty);
      },
    );

    testWidgets(
      '2. Add-to-cart + Blind Mode Checkout requires confirmation dialog and places COD order',
      (tester) async {
        final backend = _FakeBackendState();
        final (appState, voice) = await _createAuthenticatedAppState(backend);

        final product = Product.fromJson(backend.chairProduct);
        await appState.addToCartAsync(product);
        expect(appState.cartItems.length, 1);
        expect(
          backend.recordedRequests.any((r) => r == 'POST /api/v1/cart/items'),
          isTrue,
        );

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeCheckout,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CheckoutScreen), findsOneWidget);

        // Enter delivery address and tap primary checkout CTA
        await tester.enterText(
          find.byType(TextFormField).at(2),
          '12 MG Road, Bengaluru 560001',
        );
        await tester.ensureVisible(find.text('Place Order (₹3,200)'));
        await tester.tap(find.text('Place Order (₹3,200)'));
        await tester.pumpAndSettle();

        // Blind Accessibility Mode must require explicit confirmation BEFORE hitting /orders/checkout
        expect(
          voice.spoken.any((s) => s.contains('Please confirm placing your order')),
          isTrue,
        );
        expect(find.widgetWithText(FilledButton, 'Confirm Order'), findsOneWidget);
        expect(
          backend.recordedRequests.contains('POST /api/v1/orders/checkout'),
          isFalse,
        );

        await tester.tap(find.widgetWithText(FilledButton, 'Confirm Order'));
        await tester.pumpAndSettle();

        expect(
          backend.recordedRequests.contains('POST /api/v1/orders/checkout'),
          isTrue,
        );
        expect(backend.lastCheckoutIdempotencyKey, isNotNull);
        expect(appState.cartItems, isEmpty);
        expect(find.text('Order Confirmed!'), findsOneWidget);
        expect(find.textContaining('VM-TEST001'), findsWidgets);
        expect(
          voice.spoken.any((s) => s.contains('confirmed! Total')),
          isTrue,
        );
      },
    );

    testWidgets(
      '3. Simulated payment failure preserves cart; OrderHistory opens OrderDetails and cancels order',
      (tester) async {
        final backend = _FakeBackendState(failNextPayment: true)
          ..addChairToServerCart(quantity: 1);
        final (appState, voice) = await _createAuthenticatedAppState(backend);
        await appState.loadCart();

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeCheckout,
          ),
        );
        await tester.pumpAndSettle();

        // Select Simulated Online Payment and submit (triggers 402 failure)
        await tester.ensureVisible(find.text('Simulated Online Payment'));
        await tester.tap(find.text('Simulated Online Payment'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).at(2),
          '44 Park Street, Kolkata',
        );
        await tester.ensureVisible(find.text('Place Order (₹3,200)'));
        await tester.tap(find.text('Place Order (₹3,200)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm Order'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Simulated online payment failed'), findsOneWidget);
        expect(appState.cartItems.length, 1);

        // Retry succeeds now that failNextPayment flipped to false
        await tester.ensureVisible(find.text('Place Order (₹3,200)'));
        await tester.tap(find.text('Place Order (₹3,200)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm Order'));
        await tester.pumpAndSettle();

        expect(find.textContaining('VM-TEST001'), findsWidgets);
        expect(find.textContaining('Simulated Online Payment'), findsWidgets);

        // Open Order History -> Details -> Cancel Order
        await tester.scrollUntilVisible(
          find.text('View Order History'),
          200.0,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('View Order History'));
        await tester.pumpAndSettle();

        expect(find.byType(OrderHistoryScreen), findsOneWidget);
        expect(find.text('VM-TEST001'), findsOneWidget);

        await tester.ensureVisible(find.text('Details').first);
        await tester.tap(find.text('Details').first);
        await tester.pumpAndSettle();

        expect(find.byType(OrderDetailsScreen), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Cancel Order'),
          200.0,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Cancel Order'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Confirm Cancel'));
        await tester.pumpAndSettle();

        expect(
          backend.recordedRequests.any((r) => r.endsWith('/cancel')),
          isTrue,
        );
        expect(appState.orders.first.status.toLowerCase(), 'cancelled');
        expect(find.text('Cancel Order'), findsNothing);
        expect(
          voice.spoken.any((s) => s.contains('has been cancelled')),
          isTrue,
        );
      },
    );

    testWidgets(
      '4. Voice Assistant syncs backend order history & provides navigation shortcut',
      (tester) async {
        final backend = _FakeBackendState()..addChairToServerCart(quantity: 1);
        final (appState, voice) = await _createAuthenticatedAppState(backend);
        await appState.loadCart();
        await appState.checkoutOrder(
          recipientName: 'Asha Verma',
          phoneNumber: '+919876543210',
          deliveryAddress: '12 MG Road',
          paymentMethod: PaymentMethod.cashOnDelivery,
        );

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
          'Show my previous orders',
        );
        await tester.ensureVisible(find.byTooltip('Send'));
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('previous order'),
          findsWidgets,
        );
        expect(find.text('View Order History'), findsOneWidget);
      },
    );
  });
}
