import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/cart_item.dart';
import '../widgets/accessible_button.dart';
import '../widgets/demo_banner.dart';
import '../widgets/product_visual.dart';
import '../widgets/voice_command_bar.dart';

/// Accessible Shopping Cart screen with quantity controls, subtotal, total, and checkout.
class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  bool _announced = false;
  bool _syncedRemote = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    if (!_syncedRemote && appState.isAuthenticated) {
      _syncedRemote = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) appState.loadCart();
      });
    }
    if (!_announced) {
      _announced = true;
      if (appState.isBlindMode && appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final msg = appState.cartItems.isEmpty
              ? 'Your shopping cart is empty. Say open shopping plan or browse products.'
              : '${BlindVoiceNavigator.buildCartSpokenSummary(appState)} Say increase, decrease, remove item, or proceed to checkout.';
          voice.announceScreenTransition(
            context,
            msg,
            autoSpeakScreens: appState.autoSpeakScreens,
          );
        });
      }
    }
  }

  Future<void> _handleCartVoiceCommand(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    String transcript,
  ) async {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();

    final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
      context,
      appState,
      voice,
      trimmed,
      screenSummary: BlindVoiceNavigator.buildCartSpokenSummary(appState),
      helpText:
          'On Cart you can say: Read cart, Increase quantity, Decrease quantity, Remove item, Clear cart, Proceed to checkout, or Browse products.',
    );
    if (handledNav || !context.mounted) return;

    if (lower.contains('browse') || lower.contains('search product')) {
      await voice.speak('Opening product search.', context: context);
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeSearch);
      }
      return;
    }

    if (lower.contains('clear cart') ||
        lower.contains('empty cart') ||
        lower.contains('remove all')) {
      appState.clearCart();
      await voice.speak(
        'Your shopping cart has been cleared. Say browse products or open shopping plan.',
        context: context,
      );
      return;
    }

    final products = appState.cartItems.map((e) => e.product).toList();
    if (products.isNotEmpty) {
      final matched =
          BlindVoiceNavigator.pickProductFromTranscript(lower, products) ??
              (products.length == 1 ? products.first : null);
      if (matched != null) {
        final CartItem current = appState.cartItems.firstWhere(
          (c) => c.product.id == matched.id,
        );
        if (lower.contains('increase') ||
            lower.contains('add one') ||
            lower.contains('more') ||
            lower.contains('plus')) {
          final nextQty = current.quantity + 1;
          final ok = await appState.updateCartQuantityAsync(matched.id, 1);
          if (!context.mounted) return;
          final msg = ok
              ? '${matched.name} quantity $nextQty. Cart total ${Formatters.inr(appState.cartTotal)}.'
              : (appState.cartError ?? 'Unable to update quantity.');
          await voice.speak(msg, context: context);
          return;
        }
        if (lower.contains('decrease') ||
            lower.contains('reduce') ||
            lower.contains('less') ||
            lower.contains('minus')) {
          final nextQty = current.quantity - 1;
          final ok = await appState.updateCartQuantityAsync(matched.id, -1);
          if (!context.mounted) return;
          final msg = !ok
              ? (appState.cartError ?? 'Unable to update quantity.')
              : (nextQty <= 0
                  ? 'Removed ${matched.name} from cart. Cart total ${Formatters.inr(appState.cartTotal)}.'
                  : '${matched.name} quantity $nextQty. Cart total ${Formatters.inr(appState.cartTotal)}.');
          await voice.speak(msg, context: context);
          return;
        }
        if (lower.contains('remove') || lower.contains('delete')) {
          await appState.removeFromCartAsync(matched.id);
          if (context.mounted) {
            await voice.speak(
              'Removed ${matched.name} from cart. Cart total is ${Formatters.inr(appState.cartTotal)}.',
              context: context,
            );
          }
          return;
        }
      }
    }

    final parsed = await appState.executeVoiceCommandAsync(trimmed);
    if (!context.mounted) return;
    await voice.speak(parsed.spokenReply, context: context);
    if (parsed.suggestedRoute != null && context.mounted) {
      Navigator.pushNamed(context, parsed.suggestedRoute!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final items = appState.cartItems;

    return Scaffold(
      appBar: AppBar(title: Text('Cart (${appState.cartCount})')),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: BlindVoiceNavigator.buildCartSpokenSummary(appState),
              onTranscript: (text) =>
                  _handleCartVoiceCommand(context, appState, voice, text),
            )
          : null,
      body: SafeArea(
        child: items.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.shopping_cart_outlined,
                        size: 64,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        header: true,
                        child: Text(
                          'Your Cart is Empty',
                          style: textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Browse demonstration products or confirm the ₹10,000 study shopping plan.',
                        style: textTheme.bodyLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      AccessibleButton(
                        label: 'Open Demo Shopping Plan',
                        icon: Icons.playlist_add_check_rounded,
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppConstants.routeShoppingPlan,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AccessibleButton(
                        label: 'Browse Demo Products',
                        icon: Icons.search_rounded,
                        isPrimary: false,
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppConstants.routeSearch,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  if (appState.isLoadingCart) ...[
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: 10),
                  ],
                  if (appState.usingDemoCartFallback) ...[
                    const DemoDataBanner(
                      message:
                          'Guest Cart: Sign in to save your cart and orders across devices.',
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (appState.cartError != null) ...[
                    Card(
                      color: scheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          appState.cartError!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  ...items.map((item) {
                    final product = item.product;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                container: true,
                                label:
                                    '${product.name}, unit price ${Formatters.inr(item.unitPriceInr)}, quantity ${item.quantity}, line total ${Formatters.inr(item.lineTotal)}',
                                excludeSemantics: true,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ProductVisual(
                                      product: product,
                                      width: 72,
                                      height: 72,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            product.name,
                                            style: textTheme.titleMedium,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Unit price: ${Formatters.inr(item.unitPriceInr)}',
                                            style: textTheme.bodyMedium,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Line total: ${Formatters.inr(item.lineTotal)}',
                                            style: textTheme.titleMedium?.copyWith(
                                              color: scheme.primary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Semantics(
                                        button: true,
                                        label:
                                            'Decrease quantity of ${product.name}',
                                        hint: item.quantity == 1
                                            ? 'Removes item from cart'
                                            : 'Decreases quantity to ${item.quantity - 1}',
                                        excludeSemantics: true,
                                        child: IconButton.outlined(
                                          onPressed: () async {
                                            final nextQty = item.quantity - 1;
                                            final ok = await appState
                                                .updateCartQuantityAsync(
                                              product.id,
                                              -1,
                                            );
                                            if (!context.mounted) return;
                                            final msg = !ok
                                                ? (appState.cartError ??
                                                    'Unable to update quantity.')
                                                : (nextQty <= 0
                                                    ? 'Removed ${product.name} from cart.'
                                                    : '${product.name} quantity $nextQty. Cart total ${Formatters.inr(appState.cartTotal)}.');
                                            if (appState.isBlindMode) {
                                              voice.speak(msg, context: context);
                                            } else {
                                              voice.announceForTalkBack(
                                                  context, msg);
                                            }
                                          },
                                          icon: const Icon(Icons.remove),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                        ),
                                        child: Semantics(
                                          label: 'Quantity ${item.quantity}',
                                          excludeSemantics: true,
                                          child: Text(
                                            '${item.quantity}',
                                            style: textTheme.titleLarge,
                                          ),
                                        ),
                                      ),
                                      Semantics(
                                        button: true,
                                        label:
                                            'Increase quantity of ${product.name}',
                                        hint:
                                            'Increases quantity to ${item.quantity + 1}',
                                        excludeSemantics: true,
                                        child: IconButton.outlined(
                                          onPressed: () async {
                                            final nextQty = item.quantity + 1;
                                            final ok = await appState
                                                .updateCartQuantityAsync(
                                              product.id,
                                              1,
                                            );
                                            if (!context.mounted) return;
                                            final msg = !ok
                                                ? (appState.cartError ??
                                                    'Unable to increase quantity.')
                                                : '${product.name} quantity $nextQty. Cart total ${Formatters.inr(appState.cartTotal)}.';
                                            if (appState.isBlindMode) {
                                              voice.speak(msg, context: context);
                                            } else {
                                              voice.announceForTalkBack(
                                                  context, msg);
                                            }
                                          },
                                          icon: const Icon(Icons.add),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Semantics(
                                    button: true,
                                    label: 'Remove ${product.name} from cart',
                                    excludeSemantics: true,
                                    child: TextButton.icon(
                                      onPressed: () async {
                                        await appState.removeFromCartAsync(
                                          product.id,
                                        );
                                        if (!context.mounted) return;
                                        final msg =
                                            'Removed ${product.name} from cart. Cart total ${Formatters.inr(appState.cartTotal)}.';
                                        if (appState.isBlindMode) {
                                          voice.speak(msg, context: context);
                                        } else {
                                          voice.announceForTalkBack(
                                              context, msg);
                                        }
                                      },
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                      ),
                                      label: const Text('Remove'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  Card(
                    color: scheme.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Subtotal', style: textTheme.bodyLarge),
                              Text(
                                Formatters.inr(appState.cartSubtotal),
                                style: textTheme.titleMedium,
                              ),
                            ],
                          ),
                          if (appState.cartDiscount > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Discount', style: textTheme.bodyLarge),
                                Text(
                                  '-${Formatters.inr(appState.cartDiscount)}',
                                  style: textTheme.titleMedium?.copyWith(
                                    color: Colors.green.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                appState.usingDemoCartFallback
                                    ? 'Delivery (Demo)'
                                    : 'Delivery',
                                style: textTheme.bodyLarge,
                              ),
                              Text(
                                'Free',
                                style: textTheme.titleMedium?.copyWith(
                                  color: Colors.green.shade700,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 22),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(child: Text('Total', style: textTheme.titleLarge)),
                              const SizedBox(width: 8),
                              Text(
                                Formatters.inr(appState.cartTotal),
                                style: textTheme.headlineMedium?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  AccessibleButton(
                    label:
                        'Proceed to Checkout (${Formatters.inr(appState.cartTotal)})',
                    icon: Icons.lock_outline_rounded,
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppConstants.routeCheckout,
                    ),
                  ),
                ],
                ),
              ),
      ),
    );
  }
}
