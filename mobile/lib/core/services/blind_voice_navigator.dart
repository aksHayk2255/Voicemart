import 'package:material_ui/material_ui.dart';

import '../../models/product.dart';
import '../constants/app_constants.dart';
import '../state/app_state.dart';
import '../utils/formatters.dart';
import 'voice_service.dart';

/// Shared voice-first navigation and selection utilities for Blind Accessibility Mode,
/// enabling seamless hands-free movement from search to checkout.
class BlindVoiceNavigator {
  BlindVoiceNavigator._();

  /// Matches an ordinal ("first", "2nd", "#3", "last") or name/brand keyword from [transcript].
  static Product? pickProductFromTranscript(
    String transcript,
    List<Product> products,
  ) {
    if (products.isEmpty) return null;
    final lower = transcript.toLowerCase().trim();

    const ordinalMap = <String, int>{
      'first': 0,
      '1st': 0,
      'one': 0,
      '#1': 0,
      'second': 1,
      '2nd': 1,
      'two': 1,
      '#2': 1,
      'third': 2,
      '3rd': 2,
      'three': 2,
      '#3': 2,
      'fourth': 3,
      '4th': 3,
      'four': 3,
      '#4': 3,
      'fifth': 4,
      '5th': 4,
      'five': 4,
      '#5': 4,
    };

    for (final entry in ordinalMap.entries) {
      if (RegExp(r'\b' + RegExp.escape(entry.key) + r'\b').hasMatch(lower) ||
          lower.endsWith(' ${entry.key}') ||
          lower == entry.key) {
        if (entry.value < products.length) {
          return products[entry.value];
        }
      }
    }

    final numMatch = RegExp(r'\b([1-9])\b').firstMatch(lower);
    if (numMatch != null) {
      final idx = int.tryParse(numMatch.group(1) ?? '');
      if (idx != null && idx >= 1 && idx <= products.length) {
        return products[idx - 1];
      }
    }

    if (lower.contains('last')) {
      return products.last;
    }

    // Direct name or brand token match
    final cleaned = lower
        .replaceAll(
          RegExp(
            r'\b(add|select|open|view|show|details|of|to|my|the|in|cart|bag|product|item|buy|increase|decrease|remove|more|less)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (cleaned.isNotEmpty) {
      for (final p in products) {
        final nameLower = p.name.toLowerCase();
        final brandLower = (p.brand ?? '').toLowerCase();
        if (nameLower.contains(cleaned) ||
            (brandLower.isNotEmpty && brandLower.contains(cleaned))) {
          return p;
        }
      }
      final tokens = cleaned
          .split(' ')
          .where((t) => t.length >= 3)
          .toList(growable: false);
      if (tokens.isNotEmpty) {
        for (final p in products) {
          final hay = '${p.name} ${p.brand ?? ''} ${p.category}'.toLowerCase();
          if (tokens.any(hay.contains)) {
            return p;
          }
        }
      }
    }

    return null;
  }

  /// Speaks an itemized readout of the current cart.
  static String buildCartSpokenSummary(AppState appState) {
    if (appState.cartItems.isEmpty) {
      return 'Your cart is currently empty. Say search for products or open shopping plan.';
    }
    final itemsDesc = appState.cartItems
        .map(
          (item) =>
              '${item.quantity} ${item.product.name} at ${Formatters.inr(item.lineTotal)}',
        )
        .join('. ');
    return 'You have ${appState.cartCount} ${appState.cartCount == 1 ? 'item' : 'items'} in your cart: '
        '$itemsDesc. Total payable is ${Formatters.inr(appState.cartTotal)}. '
        'Say proceed to checkout to complete your order.';
  }

  /// Handles cross-screen voice navigation, summary, cart readout, and help commands.
  ///
  /// Returns `true` when [transcript] was fully handled.
  static Future<bool> handleCommonNavigationOrSummary(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    String transcript, {
    required String screenSummary,
    required String helpText,
  }) async {
    final lower = transcript.toLowerCase().trim();
    if (lower.isEmpty) {
      await voice.speak(
        'I did not catch that. Tap Speak Command and try again.',
        context: context,
      );
      return true;
    }

    if (_matchesAny(lower, [
      'repeat',
      'read summary',
      'read screen',
      'where am i',
      'screen summary',
    ])) {
      await voice.speak(screenSummary, context: context);
      return true;
    }

    if (_matchesAny(lower, ['help', 'what can i say', 'voice commands', 'commands'])) {
      await voice.speak(helpText, context: context);
      return true;
    }

    if (_matchesAny(lower, [
      'what is in my cart',
      'read my cart',
      'read cart',
      'cart total',
      'how much is my cart',
    ])) {
      await voice.speak(buildCartSpokenSummary(appState), context: context);
      return true;
    }

    if (lower == 'back' ||
        lower == 'go back' ||
        lower == 'previous screen') {
      if (Navigator.canPop(context)) {
        await voice.speak('Going back.', context: context);
        if (context.mounted) Navigator.pop(context);
      } else {
        await voice.speak('Returning to Home screen.', context: context);
        if (context.mounted) {
          Navigator.pushReplacementNamed(context, AppConstants.routeHome);
        }
      }
      return true;
    }

    if (_matchesAny(lower, [
      'go home',
      'open home',
      'home screen',
      'continue shopping',
    ])) {
      await voice.speak('Opening Home screen.', context: context);
      if (context.mounted) {
        Navigator.pushNamedAndRemoveUntil(
          context,
          AppConstants.routeHome,
          (route) => false,
        );
      }
      return true;
    }

    if (_matchesAny(lower, [
      'open voice assistant',
      'open assistant',
      'voice assistant',
      'ask assistant',
    ])) {
      await voice.speak('Opening Voice Assistant.', context: context);
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeVoiceAssistant);
      }
      return true;
    }

    if (_matchesAny(lower, [
      'open cart',
      'open my cart',
      'go to cart',
      'view cart',
      'show cart',
      'open bag',
      'view bag',
    ])) {
      await voice.speak(buildCartSpokenSummary(appState), context: context);
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeCart);
      }
      return true;
    }

    if (_matchesAny(lower, [
      'open shopping plan',
      'open plan',
      'show plan',
      'view shopping plan',
    ])) {
      await voice.speak('Opening your shopping plan.', context: context);
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeShoppingPlan);
      }
      return true;
    }

    if (_matchesAny(lower, [
      'open checkout',
      'go to checkout',
      'proceed to checkout',
      'checkout now',
      'start checkout',
    ]) ||
        lower == 'checkout') {
      if (appState.cartItems.isEmpty) {
        if (appState.activePlan.items.isNotEmpty) {
          await voice.speak(
            'Your cart is empty, but your shopping plan has ${appState.activePlan.items.length} items. Opening your shopping plan so you can confirm it first.',
            context: context,
          );
          if (context.mounted) {
            Navigator.pushNamed(context, AppConstants.routeShoppingPlan);
          }
        } else {
          await voice.speak(
            'Your cart is empty. Search or select a product before checking out.',
            context: context,
          );
        }
        return true;
      }
      await voice.speak(
        'Opening checkout for ${appState.cartCount} ${appState.cartCount == 1 ? 'item' : 'items'} totaling ${Formatters.inr(appState.cartTotal)}.',
        context: context,
      );
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeCheckout);
      }
      return true;
    }

    if (_matchesAny(lower, [
      'order history',
      'my orders',
      'open orders',
      'show orders',
    ])) {
      await voice.speak('Opening your order history.', context: context);
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeOrderHistory);
      }
      return true;
    }

    return false;
  }

  static bool _matchesAny(String input, List<String> phrases) {
    for (final phrase in phrases) {
      if (input.contains(phrase)) return true;
    }
    return false;
  }
}
