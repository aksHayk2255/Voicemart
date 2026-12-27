import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:voicemart_ai/app.dart';
import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/core/theme/app_theme.dart';
import 'package:voicemart_ai/data/demo_catalog.dart';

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

class _UnavailableSpeechToText implements SpeechToText {
  @override
  Future<bool> get hasPermission async => false;

  @override
  bool get isAvailable => false;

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
      false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubVoiceService extends VoiceService {
  _StubVoiceService() : super(speechToText: _UnavailableSpeechToText());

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
    if (!preserveErrorState) {
      resetToIdle();
    }
  }

  @override
  Future<void> stopSpeaking() async {
    resetToIdle();
  }
}

Future<AppState> _createState({
  OperatingMode mode = OperatingMode.blindAccessibility,
}) async {
  final state = AppState(apiClient: _MockApiClient());
  await state.setOperatingMode(mode);
  await state.setAutoSpeakScreens(false);
  return state;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 4 Accessibility Audit Tests', () {
    testWidgets(
      'Semantic labels, button roles, and tap target guidelines on Blind Home',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        final appState = await _createState(
          mode: OperatingMode.blindAccessibility,
        );

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: _StubVoiceService(),
            initialRoute: AppConstants.routeHome,
          ),
        );
        await tester.pumpAndSettle();

        final startVoiceNode = tester.getSemantics(
          find.bySemanticsLabel('Start Voice Shopping'),
        );
        expect(startVoiceNode.flagsCollection.isButton, isTrue);

        final cartNode = tester.getSemantics(
          find.bySemanticsLabel('Shopping Cart, 0 items'),
        );
        expect(cartNode.flagsCollection.isButton, isTrue);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        handle.dispose();
      },
    );

    testWidgets(
      'Product cards and details expose screen-reader-friendly product info',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        final appState = await _createState(mode: OperatingMode.regularShopping);

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: _StubVoiceService(),
            initialRoute: AppConstants.routeSearch,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(
            RegExp(r'ComfortMesh Ergonomic Study Chair, Furniture, ₹3,200'),
          ),
          findsOneWidget,
        );

        final detailsFinder = find
            .bySemanticsLabel('View details for ComfortMesh Ergonomic Study Chair');
        expect(detailsFinder, findsOneWidget);
        expect(
          tester.getSemantics(detailsFinder).flagsCollection.isButton,
          isTrue,
        );

        await tester.tap(detailsFinder);
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel('Read Product Details Aloud'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Add to Cart — ₹3,200'),
          findsOneWidget,
        );

        handle.dispose();
      },
    );

    testWidgets(
      'Cart and Checkout expose quantity, payment selection, and order semantics',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        final appState = await _createState(
          mode: OperatingMode.blindAccessibility,
        );
        appState.addToCart(DemoCatalog.byId('furn-chair-01'));

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: _StubVoiceService(),
            initialRoute: AppConstants.routeCart,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel('Increase quantity of ComfortMesh Ergonomic Study Chair'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Decrease quantity of ComfortMesh Ergonomic Study Chair'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Quantity 1'), findsOneWidget);

        await tester.tap(
          find.bySemanticsLabel('Increase quantity of ComfortMesh Ergonomic Study Chair'),
        );
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel('Quantity 2'), findsOneWidget);
        expect(find.text('₹6,400'), findsWidgets);

        final checkoutFinder = find.text('Proceed to Checkout (₹6,400)');
        await tester.ensureVisible(checkoutFinder);
        await tester.tap(checkoutFinder);
        await tester.pumpAndSettle();

        expect(find.text('Cash on Delivery'), findsOneWidget);
        expect(find.text('Simulated Online Payment'), findsOneWidget);
        expect(find.bySemanticsLabel('Read Order Summary Aloud'), findsOneWidget);

        handle.dispose();
      },
    );

    test('High-contrast theme boosts contrast and touch targets over standard theme', () {
      final standardLight = AppTheme.light(highContrastMode: false);
      final highContrastLight = AppTheme.light(highContrastMode: true);
      final standardDark = AppTheme.dark(highContrastMode: false);
      final highContrastDark = AppTheme.dark(highContrastMode: true);

      expect(highContrastLight.colorScheme.surface, Colors.white);
      expect(highContrastLight.colorScheme.onSurface, const Color(0xFF0A0A0A));
      expect(highContrastDark.colorScheme.onSurface, Colors.white);
      expect(
        highContrastLight.textTheme.bodyLarge!.fontSize!,
        greaterThan(standardLight.textTheme.bodyLarge!.fontSize!),
      );
      expect(
        highContrastDark.textTheme.bodyLarge!.fontSize!,
        greaterThan(standardDark.textTheme.bodyLarge!.fontSize!),
      );
    });

    testWidgets(
      'Large text scaling (2.0x) on narrow 360dp phone renders without overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final appState = await _createState(
          mode: OperatingMode.blindAccessibility,
        );
        appState.addToCart(DemoCatalog.byId('furn-chair-01'));

        for (final route in [
          AppConstants.routeHome,
          AppConstants.routeVoiceAssistant,
          AppConstants.routeSearch,
          AppConstants.routeShoppingPlan,
          AppConstants.routeProductDetails,
          AppConstants.routeCart,
          AppConstants.routeCheckout,
          AppConstants.routeSettings,
          AppConstants.routeOrderHistory,
        ]) {
          final prevOnError = FlutterError.onError;
          FlutterErrorDetails? captured;
          FlutterError.onError = (details) {
            captured ??= details;
            prevOnError?.call(details);
          };
          await tester.pumpWidget(
            VoiceMartApp(
              appState: appState,
              voiceService: _StubVoiceService(),
              initialRoute: route,
            ),
          );
          await tester.pumpAndSettle();
          FlutterError.onError = prevOnError;
          final err = tester.takeException();
          expect(
            err,
            isNull,
            reason:
                'Unexpected layout overflow on route $route at 2.0x text scale: ${captured ?? err}',
          );
        }
      },
    );

    testWidgets(
      'Voice permission failure falls back gracefully and allows text-only shopping to order completion',
      (WidgetTester tester) async {
        final appState = await _createState(
          mode: OperatingMode.blindAccessibility,
        );
        final realFailureVoice = VoiceService(
          speechToText: _UnavailableSpeechToText(),
        );

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: realFailureVoice,
            initialRoute: AppConstants.routeVoiceAssistant,
          ),
        );
        await tester.pumpAndSettle();

        // Trigger microphone button intentionally -> permission denied / unavailable
        await tester.tap(find.text('Tap Microphone to Speak'));
        await tester.pumpAndSettle();

        expect(realFailureVoice.state, VoiceState.error);
        expect(find.text('Status: Error'), findsOneWidget);

        // User can continue shopping completely via text input alternative
        await tester.enterText(
          find.byType(TextField),
          'I need a chair, table and lamp under 10000',
        );
        await tester.ensureVisible(find.byTooltip('Send'));
        await tester.tap(find.byTooltip('Send'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();

        expect(find.text('Review Shopping Plan'), findsOneWidget);
        await tester.ensureVisible(find.text('Review Shopping Plan'));
        await tester.tap(find.text('Review Shopping Plan'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Confirm Shopping Plan'));
        await tester.tap(find.text('Confirm Shopping Plan'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Proceed to Checkout (₹9,500)'));
        await tester.tap(find.text('Proceed to Checkout (₹9,500)'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Place Demo Order (₹9,500)'));
        await tester.tap(find.text('Place Demo Order (₹9,500)'));
        await tester.pumpAndSettle();

        expect(find.text('Order Confirmed!'), findsOneWidget);
        expect(appState.orders.first.totalAmount, 9500);
      },
    );
  });
}
