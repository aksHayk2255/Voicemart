import '../../data/demo_catalog.dart';
import '../../models/product.dart';
import '../../models/shopping_plan.dart';
import '../constants/app_constants.dart';
import '../utils/formatters.dart';

/// Recognized high-level user voice intents.
enum VoiceCommandIntent {
  createShoppingPlan,
  searchProducts,
  showCheaperAlternatives,
  changePlanItem,
  removePlanItem,
  repeatShoppingPlan,
  tellTotal,
  openCart,
  goToCheckout,
  cancelShopping,
  openOrderHistory,
  help,
  unknown,
}

/// Structured search parameters extracted from natural speech for `/api/v1/products`.
class VoiceSearchParams {
  const VoiceSearchParams({
    this.query = '',
    this.categoryKeyword,
    this.minPrice,
    this.maxPrice,
    this.sortBy = 'created_at',
    this.sortOrder = 'desc',
    this.inStock,
  });

  final String query;
  final String? categoryKeyword;
  final double? minPrice;
  final double? maxPrice;
  final String sortBy;
  final String sortOrder;
  final bool? inStock;
}

/// Conversational session context maintained across voice turns.
class VoiceSessionContext {
  const VoiceSessionContext({
    this.lastIntent,
    this.lastSearchQuery = '',
    this.lastCategory,
    this.lastTargetSlot,
    this.lastBudget,
    this.lastSearchInStock,
  });

  final VoiceCommandIntent? lastIntent;
  final String lastSearchQuery;
  final String? lastCategory;
  final String? lastTargetSlot;
  final double? lastBudget;
  final bool? lastSearchInStock;

  VoiceSessionContext copyWith({
    VoiceCommandIntent? lastIntent,
    String? lastSearchQuery,
    String? lastCategory,
    String? lastTargetSlot,
    double? lastBudget,
    bool? lastSearchInStock,
  }) {
    return VoiceSessionContext(
      lastIntent: lastIntent ?? this.lastIntent,
      lastSearchQuery: lastSearchQuery ?? this.lastSearchQuery,
      lastCategory: lastCategory ?? this.lastCategory,
      lastTargetSlot: lastTargetSlot ?? this.lastTargetSlot,
      lastBudget: lastBudget ?? this.lastBudget,
      lastSearchInStock: lastSearchInStock ?? this.lastSearchInStock,
    );
  }
}

/// Output produced by [VoiceCommandParser.parse].
class ParsedVoiceCommand {
  const ParsedVoiceCommand({
    required this.intent,
    required this.spokenReply,
    required this.nextContext,
    this.updatedPlan,
    this.matchedProducts = const [],
    this.searchQuery,
    this.searchParams,
    this.suggestedRoute,
    this.actionLabel,
    this.clearCartAndPlan = false,
  });

  final VoiceCommandIntent intent;
  final String spokenReply;
  final VoiceSessionContext nextContext;
  final ShoppingPlan? updatedPlan;
  final List<Product> matchedProducts;
  final String? searchQuery;
  final VoiceSearchParams? searchParams;
  final String? suggestedRoute;
  final String? actionLabel;
  final bool clearCartAndPlan;
}

/// Modular voice command parser converting speech into structured API search parameters
/// or local shopping-plan actions while preserving conversational context.
class VoiceCommandParser {
  VoiceCommandParser._();

  static const Map<String, String> _categoryKeywords = {
    'furniture': 'Furniture',
    'electronics': 'Electronics',
    'electronic': 'Electronics',
    'lighting': 'Lighting',
    'lights': 'Lighting',
    'home appliances': 'Home Appliances',
    'home appliance': 'Home Appliances',
    'appliances': 'Home Appliances',
    'appliance': 'Home Appliances',
    'accessories': 'Accessories',
    'accessory': 'Accessories',
  };

  static ParsedVoiceCommand parse(
    String rawInput, {
    required ShoppingPlan activePlan,
    required int cartCount,
    required double cartTotal,
    VoiceSessionContext context = const VoiceSessionContext(),
  }) {
    final prompt = rawInput.trim();
    final lower = prompt.toLowerCase();

    if (prompt.isEmpty) {
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.unknown,
        spokenReply:
            'I did not catch any words. Try saying "I need a chair, table and lamp under 10,000" or "Search for laptops".',
        nextContext: context,
      );
    }

    // 1. Cancel shopping
    if (_matchesAny(lower, [
      'cancel shopping',
      'cancel my shopping',
      'clear shopping',
      'reset shopping',
      'stop shopping',
      'cancel order',
      'empty cart',
    ])) {
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.cancelShopping,
        spokenReply:
            'Shopping session cancelled. Your cart has been cleared and your shopping plan has been reset.',
        nextContext: const VoiceSessionContext(
          lastIntent: VoiceCommandIntent.cancelShopping,
        ),
        clearCartAndPlan: true,
      );
    }

    // 2. Help
    if (_matchesAny(lower, ['help', 'what can you do', 'what can i say'])) {
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.help,
        spokenReply:
            'You can say: Search for laptops; Find a chair; Show lamps under 2000 rupees; Find electronics under 50000; Show cheaper products; Show available chairs; I need a chair, table and lamp under 10,000; Open my cart; or Go to checkout.',
        nextContext: context.copyWith(lastIntent: VoiceCommandIntent.help),
        suggestedRoute: AppConstants.routeShoppingPlan,
        actionLabel: 'Open Shopping Plan',
      );
    }

    // 3. Go to checkout
    if (_matchesAny(lower, [
          'go to checkout',
          'proceed to checkout',
          'checkout now',
          'complete checkout',
          'buy now',
          'place order',
        ]) ||
        lower == 'checkout') {
      if (cartCount == 0 && activePlan.items.isNotEmpty) {
        return ParsedVoiceCommand(
          intent: VoiceCommandIntent.goToCheckout,
          spokenReply:
              'Your cart is currently empty, but your shopping plan has ${activePlan.items.length} items totaling ${Formatters.inr(activePlan.totalCost)}. Opening your shopping plan so you can confirm it to the cart first.',
          nextContext:
              context.copyWith(lastIntent: VoiceCommandIntent.goToCheckout),
          suggestedRoute: AppConstants.routeShoppingPlan,
          actionLabel: 'Confirm Plan First',
        );
      }
      if (cartCount == 0) {
        return ParsedVoiceCommand(
          intent: VoiceCommandIntent.goToCheckout,
          spokenReply:
              'Your cart is empty. Search for products or start a shopping plan before checking out.',
          nextContext:
              context.copyWith(lastIntent: VoiceCommandIntent.goToCheckout),
          suggestedRoute: AppConstants.routeSearch,
          actionLabel: 'Browse Products',
        );
      }
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.goToCheckout,
        spokenReply:
            'Proceeding to checkout with $cartCount ${cartCount == 1 ? 'item' : 'items'} totaling ${Formatters.inr(cartTotal)}.',
        nextContext:
            context.copyWith(lastIntent: VoiceCommandIntent.goToCheckout),
        suggestedRoute: AppConstants.routeCheckout,
        actionLabel: 'Go to Checkout',
      );
    }

    // 4. Open cart
    if (_matchesAny(lower, [
      'open my cart',
      'open cart',
      'show my cart',
      'show cart',
      'go to cart',
      'view cart',
      'what is in my cart',
    ])) {
      final reply = cartCount == 0
          ? 'Your shopping cart is currently empty. Opening cart.'
          : 'Opening your shopping cart with $cartCount ${cartCount == 1 ? 'item' : 'items'}, total ${Formatters.inr(cartTotal)}.';
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.openCart,
        spokenReply: reply,
        nextContext: context.copyWith(lastIntent: VoiceCommandIntent.openCart),
        suggestedRoute: AppConstants.routeCart,
        actionLabel: 'Open Cart',
      );
    }

    // 5. Order history
    if (lower.contains('order') && lower.contains('history')) {
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.openOrderHistory,
        spokenReply: 'Opening your demonstration order history.',
        nextContext:
            context.copyWith(lastIntent: VoiceCommandIntent.openOrderHistory),
        suggestedRoute: AppConstants.routeOrderHistory,
        actionLabel: 'Open Order History',
      );
    }

    // 6. Repeat shopping plan
    if (_matchesAny(lower, [
      'repeat my shopping plan',
      'repeat shopping plan',
      'repeat the plan',
      'read my shopping plan',
      'read my plan',
      'what is in my plan',
    ])) {
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.repeatShoppingPlan,
        spokenReply: _formatPlanSpeech(activePlan),
        nextContext:
            context.copyWith(lastIntent: VoiceCommandIntent.repeatShoppingPlan),
        suggestedRoute: AppConstants.routeShoppingPlan,
        actionLabel: 'View Shopping Plan',
      );
    }

    // 7. Tell me the total
    if (_matchesAny(lower, [
      'tell me the total',
      'what is the total',
      "what's the total",
      'how much is the total',
      'total price',
      'total cost',
      'how much is it',
    ])) {
      final String reply;
      if (cartCount > 0 && context.lastIntent == VoiceCommandIntent.openCart) {
        reply =
            'Your cart total for $cartCount ${cartCount == 1 ? 'item' : 'items'} is ${Formatters.inr(cartTotal)}.';
      } else if (activePlan.items.isNotEmpty) {
        final cartNote = cartCount > 0
            ? ' Your cart currently has $cartCount ${cartCount == 1 ? 'item' : 'items'} totaling ${Formatters.inr(cartTotal)}.'
            : '';
        reply =
            'Your shopping plan total is ${Formatters.inr(activePlan.totalCost)} with ${Formatters.inr(activePlan.remainingBudget)} remaining from your ${Formatters.inr(activePlan.totalBudget)} budget.$cartNote';
      } else {
        reply = 'Your cart total is ${Formatters.inr(cartTotal)}.';
      }
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.tellTotal,
        spokenReply: reply,
        nextContext: context.copyWith(lastIntent: VoiceCommandIntent.tellTotal),
      );
    }

    // 8. Create multi-item study/furniture shopping plan
    if (lower.contains('chair') &&
        (lower.contains('table') || lower.contains('lamp'))) {
      final double budget = _extractBudget(lower) ?? 10000;
      final plan = DemoCatalog.defaultStudySetupPlan().copyWith(
        prompt: prompt,
        totalBudget: budget,
        createdAt: DateTime.now(),
      );
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.createShoppingPlan,
        spokenReply: _formatPlanSpeech(plan),
        updatedPlan: plan,
        nextContext: context.copyWith(
          lastIntent: VoiceCommandIntent.createShoppingPlan,
          lastBudget: budget,
        ),
        suggestedRoute: AppConstants.routeShoppingPlan,
        actionLabel: 'Review Shopping Plan',
      );
    }

    // 9. Remove item from shopping plan (e.g., "Remove the table")
    final removeTarget = _extractPlanTarget(
      lower,
      verbs: ['remove', 'delete', 'drop', 'take out'],
      plan: activePlan,
      fallbackSlot: context.lastTargetSlot,
    );
    if (removeTarget != null) {
      final idx = _findPlanItemIndex(activePlan, removeTarget);
      if (idx < 0) {
        return ParsedVoiceCommand(
          intent: VoiceCommandIntent.removePlanItem,
          spokenReply:
              'There is no $removeTarget in your current shopping plan.',
          nextContext: context.copyWith(
            lastIntent: VoiceCommandIntent.removePlanItem,
            lastTargetSlot: removeTarget,
          ),
        );
      }
      final removed = activePlan.items[idx];
      final updatedItems = List<ShoppingPlanItem>.from(activePlan.items)
        ..removeAt(idx);
      final updatedPlan = activePlan.copyWith(items: updatedItems);
      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.removePlanItem,
        spokenReply:
            'Removed ${removed.slotLabel} (${removed.product.name}) from your shopping plan. New total is ${Formatters.inr(updatedPlan.totalCost)} with ${Formatters.inr(updatedPlan.remainingBudget)} remaining.',
        updatedPlan: updatedPlan,
        nextContext: context.copyWith(
          lastIntent: VoiceCommandIntent.removePlanItem,
          lastTargetSlot: removed.slotLabel,
        ),
        suggestedRoute: AppConstants.routeShoppingPlan,
        actionLabel: 'View Updated Plan',
      );
    }

    // 10. Change / replace item in shopping plan
    final changeTarget = _extractPlanTarget(
      lower,
      verbs: ['change', 'replace', 'swap', 'switch'],
      plan: activePlan,
      fallbackSlot: context.lastTargetSlot,
    );
    if (changeTarget != null) {
      final idx = _findPlanItemIndex(activePlan, changeTarget);
      if (idx < 0) {
        return ParsedVoiceCommand(
          intent: VoiceCommandIntent.changePlanItem,
          spokenReply:
              'I could not find a $changeTarget in your current shopping plan to change.',
          nextContext: context.copyWith(
            lastIntent: VoiceCommandIntent.changePlanItem,
            lastTargetSlot: changeTarget,
          ),
        );
      }
      final current = activePlan.items[idx];
      final alternatives = _findSlotAlternatives(current);
      if (alternatives.isEmpty) {
        return ParsedVoiceCommand(
          intent: VoiceCommandIntent.changePlanItem,
          spokenReply:
              'No other ${current.slotLabel.toLowerCase()} options are available in the local demo catalog.',
          nextContext: context.copyWith(
            lastIntent: VoiceCommandIntent.changePlanItem,
            lastTargetSlot: current.slotLabel,
          ),
        );
      }
      final replacement = alternatives.first;
      final updatedItems = List<ShoppingPlanItem>.from(activePlan.items);
      updatedItems[idx] = current.copyWith(product: replacement);
      final updatedPlan = activePlan.copyWith(items: updatedItems);
      final budgetNote = updatedPlan.isWithinBudget
          ? 'Remaining budget is ${Formatters.inr(updatedPlan.remainingBudget)}.'
          : 'This exceeds your ${Formatters.inr(updatedPlan.totalBudget)} budget by ${Formatters.inr(-updatedPlan.remainingBudget)}.';

      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.changePlanItem,
        spokenReply:
            'Changed ${current.slotLabel} to ${replacement.name} at ${Formatters.inr(replacement.priceInr)}. New plan total is ${Formatters.inr(updatedPlan.totalCost)}. $budgetNote',
        updatedPlan: updatedPlan,
        nextContext: context.copyWith(
          lastIntent: VoiceCommandIntent.changePlanItem,
          lastTargetSlot: current.slotLabel,
        ),
        suggestedRoute: AppConstants.routeShoppingPlan,
        actionLabel: 'View Updated Plan',
      );
    }

    // 11. Show cheaper alternatives / cheaper products (retains search/category context!)
    if (_matchesAny(lower, [
      'cheaper',
      'less expensive',
      'lower price',
      'budget option',
      'more affordable',
    ])) {
      return _handleCheaperAlternatives(
        activePlan: activePlan,
        context: context,
      );
    }

    // 12. Structured product search (e.g., "Search for laptops", "Show lamps under 2000", "Show available chairs")
    return _handleProductSearch(
      rawPrompt: prompt,
      lowerPrompt: lower,
      context: context,
    );
  }

  static ParsedVoiceCommand _handleCheaperAlternatives({
    required ShoppingPlan activePlan,
    required VoiceSessionContext context,
  }) {
    final bool hasSearchContext =
        context.lastIntent == VoiceCommandIntent.searchProducts ||
            context.lastIntent == VoiceCommandIntent.showCheaperAlternatives ||
            context.lastSearchQuery.isNotEmpty ||
            (context.lastCategory != null && context.lastCategory!.isNotEmpty);

    if (hasSearchContext) {
      final params = VoiceSearchParams(
        query: context.lastSearchQuery,
        categoryKeyword: context.lastCategory,
        maxPrice: context.lastBudget,
        sortBy: 'price',
        sortOrder: 'asc',
        inStock: context.lastSearchInStock,
      );

      final localMatches = DemoCatalog.search(
        context.lastSearchQuery,
        category: context.lastCategory,
      ).where((p) => context.lastBudget == null || p.effectivePriceInr <= context.lastBudget!).toList()
        ..sort((a, b) => a.effectivePriceInr.compareTo(b.effectivePriceInr));

      final label = context.lastSearchQuery.isNotEmpty
          ? context.lastSearchQuery
          : (context.lastCategory ?? 'products');

      return ParsedVoiceCommand(
        intent: VoiceCommandIntent.showCheaperAlternatives,
        spokenReply:
            'Showing lower-priced options for $label sorted from lowest to highest price.',
        matchedProducts: localMatches,
        searchQuery: context.lastSearchQuery,
        searchParams: params,
        nextContext: context.copyWith(
          lastIntent: VoiceCommandIntent.showCheaperAlternatives,
        ),
        suggestedRoute: AppConstants.routeSearch,
        actionLabel: 'View Cheaper Results',
      );
    }

    // Otherwise check active shopping plan for cheaper swaps
    if (activePlan.items.isNotEmpty) {
      final List<String> suggestions = [];
      for (final item in activePlan.items) {
        final cheaper = _findSlotAlternatives(item)
            .where((p) => p.priceInr < item.product.priceInr)
            .toList()
          ..sort((a, b) => a.priceInr.compareTo(b.priceInr));
        if (cheaper.isNotEmpty) {
          final pick = cheaper.first;
          suggestions.add(
            '${item.slotLabel}: ${pick.name} at ${Formatters.inr(pick.priceInr)} (saves ${Formatters.inr(item.product.priceInr - pick.priceInr)})',
          );
        }
      }
      if (suggestions.isNotEmpty) {
        return ParsedVoiceCommand(
          intent: VoiceCommandIntent.showCheaperAlternatives,
          spokenReply:
              'Cheaper alternatives for your shopping plan: ${suggestions.join('; ')}. Say "Change the lamp" or "Change the table" to swap one.',
          nextContext: context.copyWith(
            lastIntent: VoiceCommandIntent.showCheaperAlternatives,
          ),
          suggestedRoute: AppConstants.routeShoppingPlan,
          actionLabel: 'Compare in Plan',
        );
      }
    }

    return ParsedVoiceCommand(
      intent: VoiceCommandIntent.showCheaperAlternatives,
      spokenReply: 'Showing the most affordable products sorted by price.',
      searchQuery: '',
      searchParams: const VoiceSearchParams(
        sortBy: 'price',
        sortOrder: 'asc',
      ),
      nextContext: context.copyWith(
        lastIntent: VoiceCommandIntent.showCheaperAlternatives,
        lastSearchQuery: '',
      ),
      suggestedRoute: AppConstants.routeSearch,
      actionLabel: 'Browse Affordable Items',
    );
  }

  static ParsedVoiceCommand _handleProductSearch({
    required String rawPrompt,
    required String lowerPrompt,
    required VoiceSessionContext context,
  }) {
    final double? maxBudget = _extractBudget(lowerPrompt);
    final bool? inStock =
        RegExp(r'\b(available|in stock|instock)\b').hasMatch(lowerPrompt)
            ? true
            : null;
    final String? categoryKeyword = _extractCategoryKeyword(lowerPrompt);
    var cleanedQuery = _extractSearchTerm(lowerPrompt);

    // If the user explicitly asked for a category like "Find electronics under 50000",
    // keep categoryKeyword and clear redundant generic query so all items in that category match.
    if (categoryKeyword != null &&
        _categoryKeywords.containsKey(cleanedQuery.toLowerCase())) {
      cleanedQuery = '';
    }

    final params = VoiceSearchParams(
      query: cleanedQuery,
      categoryKeyword: categoryKeyword,
      maxPrice: maxBudget,
      inStock: inStock,
      sortBy: maxBudget != null ? 'price' : 'created_at',
      sortOrder: maxBudget != null ? 'asc' : 'desc',
    );

    final matches = DemoCatalog.products.where((p) {
      if (maxBudget != null && p.effectivePriceInr > maxBudget) return false;
      if (inStock == true && !p.isAvailable) return false;
      if (categoryKeyword != null &&
          p.category.toLowerCase() != categoryKeyword.toLowerCase()) {
        return false;
      }
      if (cleanedQuery.isEmpty) return true;
      final tokens = _normalizeSearchTokens(cleanedQuery);
      if (tokens.isEmpty) return true;
      final haystack =
          '${p.name} ${p.brand ?? ''} ${p.category} ${p.description}'
              .toLowerCase();
      return tokens.any(haystack.contains);
    }).toList();

    final queryLabel = cleanedQuery.isNotEmpty
        ? cleanedQuery
        : (categoryKeyword ?? rawPrompt);
    final String summaryReply;
    if (matches.isEmpty) {
      summaryReply =
          'Searching catalog for $queryLabel${maxBudget != null ? ' under ${Formatters.inr(maxBudget)}' : ''}.';
    } else {
      final first = matches.first;
      summaryReply =
          'Found ${matches.length} ${matches.length == 1 ? 'product' : 'products'} for $queryLabel. '
          'The first product is ${first.name} priced at ${Formatters.inr(first.effectivePriceInr)}. '
          'It is currently ${first.isAvailable ? 'available' : 'out of stock'}.';
    }

    return ParsedVoiceCommand(
      intent: VoiceCommandIntent.searchProducts,
      spokenReply: summaryReply,
      matchedProducts: matches,
      searchQuery: cleanedQuery,
      searchParams: params,
      nextContext: context.copyWith(
        lastIntent: VoiceCommandIntent.searchProducts,
        lastSearchQuery: cleanedQuery,
        lastCategory: categoryKeyword,
        lastBudget: maxBudget,
        lastSearchInStock: inStock,
      ),
      suggestedRoute: AppConstants.routeSearch,
      actionLabel: 'View Search Results',
    );
  }

  static bool _matchesAny(String lower, List<String> phrases) {
    return phrases.any(lower.contains);
  }

  static double? _extractBudget(String lower) {
    final match =
        RegExp(r'(?:under|below|within|budget)\s*(?:rs\.?|inr|₹)?\s*([\d,]+)')
            .firstMatch(lower);
    if (match == null) return null;
    return double.tryParse(match.group(1)!.replaceAll(',', ''));
  }

  static String? _extractCategoryKeyword(String lower) {
    for (final entry in _categoryKeywords.entries) {
      if (RegExp('\\b${RegExp.escape(entry.key)}\\b').hasMatch(lower)) {
        return entry.value;
      }
    }
    return null;
  }

  static String? _extractPlanTarget(
    String lower, {
    required List<String> verbs,
    required ShoppingPlan plan,
    String? fallbackSlot,
  }) {
    final hasVerb = verbs.any((v) => RegExp('\\b$v\\b').hasMatch(lower));
    if (!hasVerb) return null;

    for (final slot in ['chair', 'table', 'lamp', 'desk', 'light']) {
      if (lower.contains(slot)) {
        if (slot == 'desk') return 'table';
        if (slot == 'light') return 'lamp';
        return slot;
      }
    }
    for (final item in plan.items) {
      if (lower.contains(item.slotLabel.toLowerCase())) {
        return item.slotLabel.toLowerCase();
      }
    }
    if (lower.contains('it') || lower.contains('that')) {
      return fallbackSlot?.toLowerCase();
    }
    return null;
  }

  static int _findPlanItemIndex(ShoppingPlan plan, String target) {
    return plan.items.indexWhere(
      (item) =>
          item.slotLabel.toLowerCase() == target.toLowerCase() ||
          item.product.name.toLowerCase().contains(target.toLowerCase()),
    );
  }

  static List<Product> _findSlotAlternatives(ShoppingPlanItem current) {
    final slotLower = current.slotLabel.toLowerCase();
    final sameSlot = DemoCatalog.products.where((p) {
      if (p.id == current.product.id) return false;
      if (slotLower == 'chair') return p.name.toLowerCase().contains('chair');
      if (slotLower == 'table') {
        return p.name.toLowerCase().contains('table') ||
            p.name.toLowerCase().contains('desk');
      }
      if (slotLower == 'lamp') {
        return p.name.toLowerCase().contains('lamp') ||
            p.name.toLowerCase().contains('light');
      }
      return p.category == current.product.category;
    }).toList();
    sameSlot.sort((a, b) => a.priceInr.compareTo(b.priceInr));
    return sameSlot;
  }

  static String _extractSearchTerm(String lower) {
    var cleaned = lower
        .replaceAll(
          RegExp(
            r'(?:under|below|within)\s*(?:rs\.?|inr|₹)?\s*[\d,]+\s*(?:rupees|rs|inr)?',
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'\b(search for|search|find me|find|show me|show|look for|looking for|i need|i want|buy|get me|please|available|in stock|instock|rupees|rs|inr|a|an|the|products|product|items|item|ones)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (cleaned.endsWith('s') &&
        cleaned.length > 4 &&
        !cleaned.endsWith('ss') &&
        !_categoryKeywords.containsKey(cleaned)) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  static List<String> _normalizeSearchTokens(String query) {
    return query
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 3)
        .map((t) => (t.endsWith('s') && t.length > 4 && !t.endsWith('ss'))
            ? t.substring(0, t.length - 1)
            : t)
        .toList();
  }

  static String _formatPlanSpeech(ShoppingPlan plan) {
    if (plan.items.isEmpty) {
      return 'Your shopping plan is currently empty. Say "I need a chair, table and lamp under 10,000" to create one.';
    }
    final itemsText = plan.items
        .map((i) =>
            '${i.slotLabel}: ${i.product.name} at ${Formatters.inr(i.product.priceInr)}')
        .join('. ');
    return 'Shopping plan for ${plan.prompt}. '
        '$itemsText. '
        'Total is ${Formatters.inr(plan.totalCost)} with ${Formatters.inr(plan.remainingBudget)} remaining from your ${Formatters.inr(plan.totalBudget)} budget.';
  }
}
