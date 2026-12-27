import 'package:material_ui/material_ui.dart';

import '../../data/demo_catalog.dart';
import '../../models/order.dart';
import '../../models/product.dart';
import '../../screens/accessibility_mode_screen.dart';
import '../../screens/cart_screen.dart';
import '../../screens/checkout_screen.dart';
import '../../screens/home_screen.dart';
import '../../screens/login_screen.dart';
import '../../screens/order_confirmation_screen.dart';
import '../../screens/order_details_screen.dart';
import '../../screens/order_history_screen.dart';
import '../../screens/product_comparison_screen.dart';
import '../../screens/product_details_screen.dart';
import '../../screens/product_search_screen.dart';
import '../../screens/registration_screen.dart';
import '../../screens/settings_screen.dart';
import '../../screens/shopping_plan_screen.dart';
import '../../screens/splash_screen.dart';
import '../../screens/voice_assistant_screen.dart';
import '../../screens/welcome_screen.dart';
import '../constants/app_constants.dart';

/// Centralized named navigation router for VoiceMart AI.
class AppRouter {
  AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final Object? args = settings.arguments;

    final Widget page = switch (settings.name) {
      AppConstants.routeSplash => const SplashScreen(),
      AppConstants.routeWelcome => const WelcomeScreen(),
      AppConstants.routeModeSelection => const AccessibilityModeScreen(),
      AppConstants.routeLogin => const LoginScreen(),
      AppConstants.routeRegister => const RegistrationScreen(),
      AppConstants.routeHome => const HomeScreen(),
      AppConstants.routeVoiceAssistant => const VoiceAssistantScreen(),
      AppConstants.routeSearch => ProductSearchScreen(
          initialQuery: args is String ? args : null,
        ),
      AppConstants.routeShoppingPlan => const ShoppingPlanScreen(),
      AppConstants.routeProductDetails => ProductDetailsScreen(
          product: args is Product
              ? args
              : DemoCatalog.byId(args is String ? args : 'furn-chair-01'),
        ),
      AppConstants.routeCart => const CartScreen(),
      AppConstants.routeCheckout => const CheckoutScreen(),
      AppConstants.routeOrderConfirmation => OrderConfirmationScreen(
          order: args is DemoOrder ? args : null,
        ),
      AppConstants.routeOrderHistory => const OrderHistoryScreen(),
      AppConstants.routeProductComparison => ProductComparisonScreen(
          budget: args is double ? args : null,
        ),
      AppConstants.routeOrderDetails => OrderDetailsScreen(
          order: args is DemoOrder
              ? args
              : DemoOrder(
                  id: 'N/A',
                  items: const [],
                  totalAmount: 0,
                  paymentMethod: PaymentMethod.cashOnDelivery,
                  recipientName: 'Shopper',
                  phoneNumber: '',
                  deliveryAddress: '',
                  status: 'unknown',
                  createdAt: DateTime.now(),
                ),
        ),
      AppConstants.routeSettings => const SettingsScreen(),
      _ => const WelcomeScreen(),
    };

    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => page,
    );
  }
}
