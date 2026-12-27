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
import 'package:voicemart_ai/core/services/token_storage.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/models/assistant_models.dart';
import 'package:voicemart_ai/widgets/demo_banner.dart';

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
  Future<void> stopSpeaking() async {
    resetToIdle();
  }
}

Map<String, dynamic> _sampleAssistantJson({
  required String sessionId,
  required String message,
  String intent = 'product_search',
  List<Map<String, dynamic>> products = const [],
}) {
  return {
    'session_id': sessionId,
    'message': message,
    'intent': intent,
    'requirements': {
      'intent': intent,
      'message': message,
      'budget': '50000.00',
      'currency': 'INR',
      'preferred_brand': 'ASUS',
      'items': [
        {
          'query': 'laptop',
          'category': 'Electronics',
          'quantity': 1,
          'max_price': '50000.00',
          'brand': 'ASUS',
          'attributes': ['programming'],
          'in_stock_only': true,
        },
      ],
      'availability_required': true,
      'requires_clarification': false,
      'clarification_question': null,
    },
    'requires_clarification': false,
    'clarification_question': null,
    'products': products,
    'metadata': {
      'model': 'gemini-2.5-flash',
      'grounded_product_count': products.length,
      'estimated_matched_total': products.isNotEmpty ? '42999.00' : null,
      'remaining_budget': products.isNotEmpty ? '7001.00' : null,
      'history_message_count': 2,
      'source': 'gemini',
    },
  };
}

Map<String, dynamic> _sampleGroundedProduct() {
  return {
    'id': 'prod-asus-01',
    'sku': 'ASUS-VB15',
    'name': 'ASUS VivoBook 15 Programming Laptop',
    'brand': 'ASUS',
    'description': 'High-contrast matte display laptop for coding.',
    'price': '45999.00',
    'discount_price': '42999.00',
    'currency': 'INR',
    'stock_quantity': 6,
    'image_url': null,
    'rating': null,
    'review_count': 0,
    'is_active': true,
    'is_available': true,
    'availability_status': 'In Stock',
    'is_featured': true,
    'category_id': 'cat-elec',
    'category': {
      'id': 'cat-elec',
      'name': 'Electronics',
      'slug': 'electronics',
      'description': 'Electronics',
      'image_url': null,
      'is_active': true,
      'created_at': '2026-12-17T10:00:00Z',
      'updated_at': '2026-12-17T10:00:00Z',
    },
    'attributes': {
      'specifications': {'RAM': '16 GB', 'Storage': '512 GB SSD'},
      'features': ['Anti-glare 15.6-inch screen'],
      'image_key': 'laptop',
    },
    'spoken_summary': null,
    'created_at': '2026-12-17T10:00:00Z',
    'updated_at': '2026-12-17T10:00:00Z',
  };
}

Future<AppState> _authenticatedAppState(
  http.Client mockHttp, {
  OperatingMode mode = OperatingMode.blindAccessibility,
}) async {
  final tokenStorage = InMemoryTokenStorage();
  await tokenStorage.saveToken('jwt.phase7.token');
  final apiClient = ApiClient(
    baseUrl: 'http://test.local',
    httpClient: mockHttp,
  );
  final appState = AppState(
    apiClient: apiClient,
    tokenStorage: tokenStorage,
  );
  await appState.initialize();
  await appState.setOperatingMode(mode);
  return appState;
}

http.Response _utf8Json(Object payload, [int statusCode = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(payload)),
    statusCode,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 7 Flutter Gemini Assistant Integration Tests', () {
    test('1 & 2. ApiClient sends authenticated /assistant/chat request and parses structured response',
        () async {
      late http.Request capturedReq;
      final api = ApiClient(
        baseUrl: 'http://test.local',
        httpClient: MockClient((request) async {
          capturedReq = request;
          return _utf8Json(
            _sampleAssistantJson(
              sessionId: 'sess-101',
              message: 'Found ASUS VivoBook 15 Programming Laptop at ₹42,999.',
              products: [_sampleGroundedProduct()],
            ),
          );
        }),
      );

      final AssistantChatResponse resp = await api.sendAssistantChat(
        accessToken: 'jwt.abc',
        message: 'Find a laptop for programming under 50000',
        sessionId: 'sess-prev',
        language: 'en-IN',
      );

      expect(capturedReq.url.path, '/assistant/chat');
      expect(capturedReq.headers['Authorization'], 'Bearer jwt.abc');
      final sentBody = jsonDecode(capturedReq.body) as Map<String, dynamic>;
      expect(sentBody['session_id'], 'sess-prev');
      expect(sentBody['language'], 'en-IN');

      expect(resp.sessionId, 'sess-101');
      expect(resp.intent, 'product_search');
      expect(resp.requirements.budget, 50000);
      expect(resp.requirements.items.single.query, 'laptop');
      expect(resp.products.single.name, 'ASUS VivoBook 15 Programming Laptop');
      expect(resp.products.single.effectivePriceInr, 42999);
      expect(resp.metadata.model, 'gemini-2.5-flash');
      expect(resp.metadata.remainingBudget, 7001);
    });

    testWidgets('3 & 7. VoiceAssistantScreen shows loading state and renders grounded PostgreSQL products',
        (WidgetTester tester) async {
      final completer = Completer<http.Response>();
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode({
              'id': 'user-1',
              'email': 'shopper@example.com',
              'full_name': 'Shopper',
              'role': 'customer',
              'is_active': true,
              'is_verified': true,
              'created_at': '2026-12-17T10:00:00Z',
              'updated_at': '2026-12-17T10:00:00Z',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/assistant/chat')) {
          return completer.future;
        }
        return http.Response('{}', 404);
      });

      final appState = await _authenticatedAppState(
        mockHttp,
        mode: OperatingMode.regularShopping,
      );
      final voice = _RecordingVoiceService();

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
        'Find a laptop for programming under 50000',
      );
      await tester.ensureVisible(find.byTooltip('Send'));
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();

      expect(appState.isProcessingAssistant, isTrue);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      completer.complete(
        _utf8Json(
          _sampleAssistantJson(
            sessionId: 'sess-live-1',
            message:
                'I found ASUS VivoBook 15 Programming Laptop priced at ₹42,999 in stock.',
            products: [_sampleGroundedProduct()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(appState.isProcessingAssistant, isFalse);
      expect(appState.usingAssistantFallback, isFalse);
      expect(find.text('Smart Assistant'), findsOneWidget);
      expect(
        find.text('ASUS ASUS VivoBook 15 Programming Laptop'),
        findsOneWidget,
      );

      final prodTile = find.text('ASUS ASUS VivoBook 15 Programming Laptop');
      await tester.ensureVisible(prodTile);
      await tester.tap(prodTile);
      await tester.pumpAndSettle();

      expect(find.text('Product Details'), findsOneWidget);
      expect(find.text('ASUS VivoBook 15 Programming Laptop'), findsOneWidget);
    });

    testWidgets('4 & 5. Gemini API error displays explicit Local Command Fallback without claiming AI ran',
        (WidgetTester tester) async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode({
              'id': 'user-1',
              'email': 'shopper@example.com',
              'full_name': 'Shopper',
              'role': 'customer',
              'is_active': true,
              'is_verified': true,
              'created_at': '2026-12-17T10:00:00Z',
              'updated_at': '2026-12-17T10:00:00Z',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/assistant/chat')) {
          return _utf8Json(
            {
              'error': {
                'code': 'gemini_not_configured',
                'message': 'Gemini AI is not configured on the backend.',
              }
            },
            503,
          );
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/products/search')) {
          throw const SocketException('Offline');
        }
        return http.Response('{}', 404);
      });

      final appState = await _authenticatedAppState(mockHttp);
      final voice = _RecordingVoiceService();

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: voice,
          initialRoute: AppConstants.routeVoiceAssistant,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Search for laptops');
      await tester.ensureVisible(find.byTooltip('Send'));
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(appState.usingAssistantFallback, isTrue);
      expect(find.byType(DemoDataBanner), findsOneWidget);
      expect(
        find.textContaining('Offline Assistant:'),
        findsWidgets,
      );
      expect(
        appState.lastAssistantResponse,
        contains('Assistant is offline right now'),
      );
    });

    test('6 & 8. Session ID persists across multi-turn chats and Blind Mode speaks Gemini reply',
        () async {
      final List<Map<String, dynamic>> sentPayloads = [];
      int turn = 0;

      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode({
              'id': 'user-1',
              'email': 'blind@example.com',
              'full_name': 'Blind Shopper',
              'role': 'customer',
              'is_active': true,
              'is_verified': true,
              'created_at': '2026-12-17T10:00:00Z',
              'updated_at': '2026-12-17T10:00:00Z',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/assistant/chat')) {
          turn += 1;
          sentPayloads.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _utf8Json(
            _sampleAssistantJson(
              sessionId: 'sess-persistent-99',
              message: turn == 1
                  ? 'Found laptops under ₹50,000.'
                  : 'Only ASUS VivoBook 15 Programming Laptop matches at ₹42,999.',
              products: [_sampleGroundedProduct()],
            ),
          );
        }
        return http.Response('{}', 404);
      });

      final appState = await _authenticatedAppState(
        mockHttp,
        mode: OperatingMode.blindAccessibility,
      );

      final res1 =
          await appState.submitAssistantMessage('Find laptops under 50000.');
      expect(res1.spokenReply, contains('Found laptops under ₹50,000'));
      expect(appState.assistantSessionId, 'sess-persistent-99');
      expect(sentPayloads[0].containsKey('session_id'), isFalse);

      final res2 = await appState.submitAssistantMessage('Only show ASUS.');
      expect(sentPayloads[1]['session_id'], 'sess-persistent-99');
      expect(res2.spokenReply, contains('ASUS VivoBook 15 Programming Laptop'));

      appState.startNewAssistantConversation();
      expect(appState.assistantSessionId, isNull);
    });

    testWidgets(
      '9 & 10. VoiceAssistantScreen displays LangGraph budget summary, clarification, and deterministic fallback clearly',
      (WidgetTester tester) async {
        int callIndex = 0;
        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            return _utf8Json({
              'id': 'user-1',
              'email': 'planner@example.com',
              'full_name': 'Planner',
              'role': 'customer',
              'is_active': true,
              'is_verified': true,
              'created_at': '2026-12-17T10:00:00Z',
              'updated_at': '2026-12-17T10:00:00Z',
            });
          }
          if (request.url.path.endsWith('/assistant/chat')) {
            callIndex += 1;
            if (callIndex == 1) {
              // Budgeted shopping plan response from LangGraph
              return _utf8Json({
                'session_id': 'sess-lg-1',
                'message':
                    'Selected chair, table, and lamp totaling ₹9,500 with ₹500 left.',
                'intent': 'shopping_request',
                'requirements': {
                  'intent': 'shopping_request',
                  'message': 'Planned under ₹10,000',
                  'budget': '10000.00',
                  'currency': 'INR',
                  'items': [],
                },
                'requires_clarification': false,
                'clarification_question': null,
                'products': [_sampleGroundedProduct()],
                'metadata': {
                  'model': 'gemini-2.5-flash',
                  'grounded_product_count': 1,
                  'estimated_matched_total': '9500.00',
                  'remaining_budget': '500.00',
                  'history_message_count': 2,
                  'source': 'gemini',
                  'ai_generated': true,
                  'agent_trace': [
                    'intent_agent',
                    'requirement_agent',
                    'product_search_agent',
                    'comparison_agent',
                    'budget_agent',
                    'response_agent',
                  ],
                  'budget_feasible': true,
                  'recommendations': [],
                },
              });
            }
            if (callIndex == 2) {
              // Clarification response
              return _utf8Json({
                'session_id': 'sess-lg-1',
                'message':
                    'Which bedroom items do you want first, and what is your budget?',
                'intent': 'clarification_needed',
                'requirements': {
                  'intent': 'clarification_needed',
                  'message': 'Need clarification',
                  'currency': 'INR',
                  'items': [],
                  'requires_clarification': true,
                  'clarification_question':
                      'Which bedroom items do you want first, and what is your budget?',
                },
                'requires_clarification': true,
                'clarification_question':
                    'Which bedroom items do you want first, and what is your budget?',
                'products': [],
                'metadata': {
                  'model': 'gemini-2.5-flash',
                  'grounded_product_count': 0,
                  'history_message_count': 4,
                  'source': 'gemini',
                  'ai_generated': true,
                  'agent_trace': [
                    'intent_agent',
                    'requirement_agent',
                    'response_agent',
                  ],
                },
              });
            }
            // Server-side deterministic fallback response
            return _utf8Json({
              'session_id': 'sess-lg-1',
              'message': 'Top option: ASUS VivoBook 15 Programming Laptop at ₹42,999.',
              'intent': 'product_search',
              'requirements': {
                'intent': 'product_search',
                'message': 'Fallback search',
                'currency': 'INR',
                'items': [],
              },
              'requires_clarification': false,
              'products': [_sampleGroundedProduct()],
              'metadata': {
                'model': 'gemini-2.5-flash',
                'grounded_product_count': 1,
                'history_message_count': 6,
                'source': 'deterministic_fallback',
                'ai_generated': false,
                'fallback_reason': 'gemini_unavailable',
                'agent_trace': [
                  'intent_agent',
                  'requirement_agent',
                  'product_search_agent',
                  'response_agent',
                ],
              },
            });
          }
          return http.Response('{}', 404);
        });

        final appState = await _authenticatedAppState(
          mockHttp,
          mode: OperatingMode.blindAccessibility,
        );
        final voice = _RecordingVoiceService();

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: voice,
            initialRoute: AppConstants.routeVoiceAssistant,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Budget information displayed + trace parsed
        await tester.enterText(
          find.byType(TextField),
          'I need a chair, table and lamp under ₹10,000.',
        );
        await tester.ensureVisible(find.byTooltip('Send'));
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();

        expect(find.text('Total: ₹9,500 • Remaining: ₹500'), findsOneWidget);
        expect(appState.lastAssistantPayload?.metadata.budgetFeasible, isTrue);
        expect(
          appState.lastAssistantPayload?.metadata.agentTrace,
          contains('budget_agent'),
        );
        expect(voice.spoken.last, contains('₹9,500'));

        // 2. Clarification question rendered
        await tester.enterText(
          find.byType(TextField),
          'I am furnishing my new bedroom.',
        );
        await tester.ensureVisible(find.byTooltip('Send'));
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Which bedroom items do you want first'),
          findsWidgets,
        );
        expect(
          appState.lastAssistantPayload?.requiresClarification,
          isTrue,
        );

        // 3. Backend deterministic_fallback flagged explicitly
        await tester.enterText(find.byType(TextField), 'Find laptops');
        await tester.ensureVisible(find.byTooltip('Send'));
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();

        expect(appState.usingAssistantFallback, isTrue);
        expect(
          find.text('Offline Mode'),
          findsOneWidget,
        );
        expect(find.byType(DemoDataBanner), findsOneWidget);
      },
    );
  });
}
