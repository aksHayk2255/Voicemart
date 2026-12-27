import 'product.dart';

/// A single slot inside a multi-product budget-aware shopping plan.
class ShoppingPlanItem {
  const ShoppingPlanItem({
    required this.slotLabel,
    required this.product,
  });

  final String slotLabel;
  final Product product;

  ShoppingPlanItem copyWith({String? slotLabel, Product? product}) {
    return ShoppingPlanItem(
      slotLabel: slotLabel ?? this.slotLabel,
      product: product ?? this.product,
    );
  }
}

/// Multi-product shopping plan with live total and remaining budget calculations.
class ShoppingPlan {
  const ShoppingPlan({
    required this.id,
    required this.prompt,
    required this.totalBudget,
    required this.items,
    required this.createdAt,
    this.isDemoData = true,
  });

  final String id;
  final String prompt;
  final double totalBudget;
  final List<ShoppingPlanItem> items;
  final DateTime createdAt;
  final bool isDemoData;

  double get totalCost =>
      items.fold<double>(0, (sum, item) => sum + item.product.priceInr);

  double get remainingBudget => totalBudget - totalCost;

  bool get isWithinBudget => remainingBudget >= 0;

  ShoppingPlan copyWith({
    String? id,
    String? prompt,
    double? totalBudget,
    List<ShoppingPlanItem>? items,
    DateTime? createdAt,
  }) {
    return ShoppingPlan(
      id: id ?? this.id,
      prompt: prompt ?? this.prompt,
      totalBudget: totalBudget ?? this.totalBudget,
      items: items ?? this.items,
      createdAt: createdAt ?? this.createdAt,
      isDemoData: isDemoData,
    );
  }
}

/// Conversational turn recorded on the Voice Assistant screen.
class VoiceMessage {
  const VoiceMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.actionLabel,
    this.actionRoute,
    this.products = const [],
    this.isFallback = false,
    this.sourceLabel,
    this.budgetSummary,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final String? actionLabel;
  final String? actionRoute;
  final List<Product> products;
  final bool isFallback;
  final String? sourceLabel;
  final String? budgetSummary;
}
