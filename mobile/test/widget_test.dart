import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voicemart_ai/app.dart';
import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';
import 'package:voicemart_ai/core/utils/formatters.dart';
import 'package:voicemart_ai/data/demo_catalog.dart';

class _StubApiClient extends ApiClient {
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

class _StubVoiceService extends VoiceService {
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
    resetToIdle();
  }

  @override
  Future<void> stopSpeaking() async {
    resetToIdle();
  }
}

Future<AppState> _createTestState({
  OperatingMode mode = OperatingMode.blindAccessibility,
}) async {
  final appState = AppState(apiClient: _StubApiClient());
  await appState.setOperatingMode(mode);
  await appState.setAutoSpeakScreens(false);
  return appState;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Demo catalog contains >= 20 products across 5 categories & INR formatter works', () {
    expect(DemoCatalog.products.length, greaterThanOrEqualTo(20));
    expect(DemoCatalog.categories, containsAll([
      'Furniture',
      'Electronics',
      'Home appliances',
      'Lighting',
      'Accessories',
    ]));
    expect(Formatters.inr(9500), '₹9,500');
    expect(Formatters.inr(10000), '₹10,000');
    expect(Formatters.inr(500), '₹500');
  });

  testWidgets('Welcome screen navigates to Accessibility Mode selection',
      (WidgetTester tester) async {
    final appState = await _createTestState();

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeWelcome,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start Shopping'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);

    await tester.ensureVisible(find.text('Start Shopping'));
    await tester.tap(find.text('Start Shopping'));
    await tester.pumpAndSettle();

    expect(find.text('Blind Accessibility Mode'), findsOneWidget);
    expect(find.text('Regular Shopping Mode'), findsOneWidget);
  });

  testWidgets('Home adapts between Blind Accessibility and Regular modes',
      (WidgetTester tester) async {
    final appState = await _createTestState(mode: OperatingMode.blindAccessibility);

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeHome,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start Voice Shopping'), findsOneWidget);
    expect(find.text('Repeat Last Response'), findsOneWidget);
    expect(find.text('Help Command'), findsOneWidget);

    await appState.setOperatingMode(OperatingMode.regularShopping);
    await tester.pumpAndSettle();

    expect(find.text('Featured Products'), findsOneWidget);
    expect(find.text('Categories'), findsOneWidget);
  });

  testWidgets('Shopping Plan displays ₹10,000 study setup, updates budget, and confirms to Cart',
      (WidgetTester tester) async {
    final appState = await _createTestState();

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeShoppingPlan,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chair: ₹3,200'), findsOneWidget);
    expect(find.text('Table: ₹4,800'), findsOneWidget);
    expect(find.text('Lamp: ₹1,500'), findsOneWidget);
    expect(find.text('₹9,500'), findsOneWidget);
    expect(find.text('₹500'), findsOneWidget);

    final confirmBtn = find.text('Confirm Shopping Plan');
    await tester.ensureVisible(confirmBtn);
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();

    expect(appState.cartCount, 3);
    expect(appState.cartTotal, 9500);
    expect(find.text('Cart (3)'), findsOneWidget);
  });

  testWidgets('Cart quantity controls update totals and Checkout completes Demo Order',
      (WidgetTester tester) async {
    final appState = await _createTestState();
    appState.addToCart(DemoCatalog.byId('light-lamp-01')); // ₹1,500

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeCart,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('₹1,500'), findsWidgets);

    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();

    expect(appState.cartCount, 2);
    expect(appState.cartTotal, 3000);

    final checkoutBtn = find.text('Proceed to Checkout (₹3,000)');
    await tester.ensureVisible(checkoutBtn);
    await tester.tap(checkoutBtn);
    await tester.pumpAndSettle();

    expect(find.text('Cash on Delivery'), findsOneWidget);
    expect(find.text('Simulated Online Payment'), findsOneWidget);

    final placeOrderBtn = find.text('Place Demo Order (₹3,000)');
    await tester.ensureVisible(placeOrderBtn);
    await tester.tap(placeOrderBtn);
    await tester.pumpAndSettle();

    expect(find.text('Order Confirmed!'), findsOneWidget);
    expect(appState.cartCount, 0);
    expect(appState.orders.first.totalAmount, 3000);
  });

  testWidgets('Voice Assistant processes text prompt and shows response',
      (WidgetTester tester) async {
    final appState = await _createTestState();

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeVoiceAssistant,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Status: Idle'), findsOneWidget);

    final chip = find.text('Chair, table & lamp under ₹10,000');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.textContaining('Total is ₹9,500'), findsWidgets);
  });

  testWidgets('Settings screen toggles theme, language, and verifies semantic labels',
      (WidgetTester tester) async {
    final semanticsHandle = tester.ensureSemantics();
    final appState = await _createTestState();

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeSettings,
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Dark'));
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(appState.themeMode, ThemeMode.dark);
    expect(find.bySemanticsLabel(RegExp('Operating Mode')), findsWidgets);

    semanticsHandle.dispose();
  });

  testWidgets('Product Search filters by category and opens Product Details cleanly in landscape',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(920, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = await _createTestState(mode: OperatingMode.regularShopping);

    await tester.pumpWidget(
      VoiceMartApp(
        appState: appState,
        voiceService: _StubVoiceService(),
        initialRoute: AppConstants.routeSearch,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lighting'));
    await tester.pumpAndSettle();

    expect(find.text('LumiTouch Warm LED Desk Lamp'), findsOneWidget);

    await tester.ensureVisible(find.text('Details').first);
    await tester.tap(find.text('Details').first);
    await tester.pumpAndSettle();

    expect(find.text('Read Product Details Aloud'), findsOneWidget);
    expect(find.text('Specifications'), findsOneWidget);
  });
}
