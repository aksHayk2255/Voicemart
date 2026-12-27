import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:voicemart_ai/app.dart';
import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/models/order.dart';
import 'package:voicemart_ai/screens/cart_screen.dart';
import 'package:voicemart_ai/screens/checkout_screen.dart';
import 'package:voicemart_ai/screens/order_confirmation_screen.dart';
import 'package:voicemart_ai/screens/product_details_screen.dart';
import 'package:voicemart_ai/screens/product_search_screen.dart';

class _MockApiClient extends ApiClient {
  @override
  Future<HealthStatus> checkHealth() async {
    return const HealthStatus(
      status: 'ok',
      appName: 'VoiceMart AI',
      version: '0.2.0',
      environment: 'test',
    );
  }
}

class _DummySpeechToText implements SpeechToText {
  @override
  Future<bool> get hasPermission async => true;

  @override
  bool get isAvailable => true;

  @override
  bool get isListening => false;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async =>
      true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ScriptedVoiceService extends VoiceService {
  _ScriptedVoiceService(Iterable<String> commands)
      : _queue = Queue<String>.from(commands),
        super(speechToText: _DummySpeechToText());

  final Queue<String> _queue;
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
  }

  @override
  Future<bool> startListening({
    required ValueChanged<String> onTranscript,
    ValueChanged<String>? onFinalTranscript,
    BuildContext? context,
  }) async {
    if (_queue.isEmpty) return false;
    final cmd = _queue.removeFirst();
    onTranscript(cmd);
    onFinalTranscript?.call(cmd);
    return true;
  }
}

void main() {
  testWidgets(
    'Blind Accessibility Mode completes entire flow by voice from Search to Order Confirmation',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState(apiClient: _MockApiClient());
      await appState.setOperatingMode(OperatingMode.blindAccessibility);
      await appState.setAutoSpeakScreens(true);
      final initialOrderCount = appState.orders.length;

      final voice = _ScriptedVoiceService([
        'Search for chair',
        'Open first result',
        'Add to cart',
        'Go to cart',
        'Increase chair quantity',
        'Proceed to checkout',
        'Set address to 18 MG Road Bengaluru 560001',
        'Online payment',
        'Place order',
        'Yes confirm order',
      ]);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: voice,
          initialRoute: AppConstants.routeSearch,
        ),
      );
      await tester.pumpAndSettle();

      Future<void> speakNextCommand() async {
        final speakBtn = find.text('Speak Command');
        expect(speakBtn, findsOneWidget);
        await tester.tap(speakBtn);
        await tester.pumpAndSettle();
      }

      expect(find.byType(ProductSearchScreen), findsOneWidget);

      // 1. Search by voice on Search screen
      await speakNextCommand();
      expect(voice.spokenMessages.last, contains('Found'));

      // 2. Open first result by voice -> ProductDetailsScreen
      await speakNextCommand();
      expect(find.byType(ProductDetailsScreen), findsOneWidget);

      // 3. Add product to cart by voice on ProductDetailsScreen
      await speakNextCommand();
      expect(appState.cartCount, 1);
      expect(voice.spokenMessages.last, contains('Added'));

      // 4. Open cart by voice -> CartScreen
      await speakNextCommand();
      expect(find.byType(CartScreen), findsOneWidget);

      // 5. Increase quantity by voice on CartScreen
      await speakNextCommand();
      expect(appState.cartCount, 2);

      // 6. Proceed to checkout by voice -> CheckoutScreen
      await speakNextCommand();
      expect(find.byType(CheckoutScreen), findsOneWidget);

      // 7. Set delivery address by voice
      await speakNextCommand();
      expect(find.text('18 MG Road Bengaluru 560001'), findsOneWidget);

      // 8. Select payment method by voice
      await speakNextCommand();
      expect(
        voice.spokenMessages.last,
        contains(PaymentMethod.simulatedOnlinePayment.displayName),
      );

      // 9. First voice step: request order placement -> asks confirmation
      await speakNextCommand();
      expect(find.text('Awaiting Final Order Confirmation'), findsOneWidget);
      expect(voice.spokenMessages.last, contains('Say yes confirm order'));

      // 10. Second voice step: explicit voice confirmation -> OrderConfirmationScreen
      await speakNextCommand();
      expect(find.byType(OrderConfirmationScreen), findsOneWidget);
      expect(find.text('Order Confirmed!'), findsOneWidget);
      expect(appState.orders.length, initialOrderCount + 1);
      expect(
        appState.orders.first.deliveryAddress,
        '18 MG Road Bengaluru 560001',
      );
      expect(
        appState.orders.first.paymentMethod,
        PaymentMethod.simulatedOnlinePayment,
      );
    },
  );
}
