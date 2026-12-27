import 'product.dart';
import 'recommendation_models.dart';

/// Structured item requirement extracted by Gemini on the backend.
class AssistantItemRequirement {
  const AssistantItemRequirement({
    required this.query,
    this.category,
    this.quantity = 1,
    this.maxPrice,
    this.brand,
    this.attributes = const [],
    this.inStockOnly = false,
  });

  final String query;
  final String? category;
  final int quantity;
  final double? maxPrice;
  final String? brand;
  final List<String> attributes;
  final bool inStockOnly;

  factory AssistantItemRequirement.fromJson(Map<String, dynamic> json) {
    final rawAttrs = json['attributes'];
    final attrs = rawAttrs is List
        ? rawAttrs.map((e) => e.toString()).toList()
        : const <String>[];
    return AssistantItemRequirement(
      query: json['query'] as String? ?? '',
      category: json['category'] as String?,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      maxPrice: _parseNum(json['max_price']),
      brand: json['brand'] as String?,
      attributes: attrs,
      inStockOnly: json['in_stock_only'] as bool? ?? false,
    );
  }
}

/// Validated requirements object returned inside [AssistantChatResponse].
class AssistantRequirements {
  const AssistantRequirements({
    required this.intent,
    required this.message,
    this.budget,
    this.currency = 'INR',
    this.preferredBrand,
    this.items = const [],
    this.availabilityRequired = false,
    this.requiresClarification = false,
    this.clarificationQuestion,
  });

  final String intent;
  final String message;
  final double? budget;
  final String currency;
  final String? preferredBrand;
  final List<AssistantItemRequirement> items;
  final bool availabilityRequired;
  final bool requiresClarification;
  final String? clarificationQuestion;

  factory AssistantRequirements.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(AssistantItemRequirement.fromJson)
            .toList()
        : const <AssistantItemRequirement>[];
    return AssistantRequirements(
      intent: json['intent'] as String? ?? 'unsupported',
      message: json['message'] as String? ?? '',
      budget: _parseNum(json['budget']),
      currency: json['currency'] as String? ?? 'INR',
      preferredBrand: json['preferred_brand'] as String?,
      items: items,
      availabilityRequired: json['availability_required'] as bool? ?? false,
      requiresClarification: json['requires_clarification'] as bool? ?? false,
      clarificationQuestion: json['clarification_question'] as String?,
    );
  }
}

/// Metadata accompanying a Gemini/LangGraph assistant response.
class AssistantMetadata {
  const AssistantMetadata({
    required this.model,
    this.groundedProductCount = 0,
    this.estimatedMatchedTotal,
    this.remainingBudget,
    this.historyMessageCount = 0,
    this.source = 'gemini',
    this.aiGenerated = true,
    this.fallbackReason,
    this.agentTrace = const [],
    this.budgetFeasible,
    this.recommendations = const [],
    this.structuredRecommendations = const [],
    this.cartSummary,
    this.orderData,
    this.orders = const [],
    this.suggestedRoute,
  });

  final String model;
  final int groundedProductCount;
  final double? estimatedMatchedTotal;
  final double? remainingBudget;
  final int historyMessageCount;
  final String source;
  final bool aiGenerated;
  final String? fallbackReason;
  final List<String> agentTrace;
  final bool? budgetFeasible;
  final List<String> recommendations;
  final List<RecommendedProductItem> structuredRecommendations;
  final Map<String, dynamic>? cartSummary;
  final Map<String, dynamic>? orderData;
  final List<Map<String, dynamic>> orders;
  final String? suggestedRoute;

  bool get isFallback => !aiGenerated || source == 'deterministic_fallback';

  factory AssistantMetadata.fromJson(Map<String, dynamic> json) {
    final rawTrace = json['agent_trace'];
    final trace = rawTrace is List
        ? rawTrace.map((e) => e.toString()).toList()
        : const <String>[];
    final rawRecs = json['recommendations'];
    final recs = <String>[];
    final structuredRecs = <RecommendedProductItem>[];
    if (rawRecs is List) {
      for (final rec in rawRecs) {
        if (rec is Map<String, dynamic>) {
          if (rec['reason'] != null) {
            recs.add(rec['reason'].toString());
          }
          if (rec['product'] != null || rec['recommended_product'] != null || rec['product_id'] != null) {
            structuredRecs.add(RecommendedProductItem.fromJson(rec));
          }
        } else if (rec != null) {
          recs.add(rec.toString());
        }
      }
    }
    final src = json['source'] as String? ?? 'gemini';
    return AssistantMetadata(
      model: json['model'] as String? ?? 'gemini',
      groundedProductCount:
          (json['grounded_product_count'] as num?)?.toInt() ?? 0,
      estimatedMatchedTotal: _parseNum(json['estimated_matched_total']),
      remainingBudget: _parseNum(json['remaining_budget']),
      historyMessageCount:
          (json['history_message_count'] as num?)?.toInt() ?? 0,
      source: src,
      aiGenerated:
          json['ai_generated'] as bool? ?? (src != 'deterministic_fallback'),
      fallbackReason: json['fallback_reason'] as String?,
      agentTrace: trace,
      budgetFeasible: json['budget_feasible'] as bool?,
      recommendations: recs,
      structuredRecommendations: structuredRecs,
      cartSummary: json['cart_summary'] is Map<String, dynamic>
          ? json['cart_summary'] as Map<String, dynamic>
          : null,
      orderData: json['order_data'] is Map<String, dynamic>
          ? json['order_data'] as Map<String, dynamic>
          : null,
      orders: json['orders'] is List
          ? (json['orders'] as List).whereType<Map<String, dynamic>>().toList()
          : const [],
      suggestedRoute: json['suggested_route'] as String?,
    );
  }
}

/// Response returned by `POST /api/v1/assistant/chat`.
class AssistantChatResponse {
  const AssistantChatResponse({
    required this.sessionId,
    required this.message,
    required this.intent,
    required this.requirements,
    required this.requiresClarification,
    this.clarificationQuestion,
    this.products = const [],
    required this.metadata,
  });

  final String sessionId;
  final String message;
  final String intent;
  final AssistantRequirements requirements;
  final bool requiresClarification;
  final String? clarificationQuestion;
  final List<Product> products;
  final AssistantMetadata metadata;

  factory AssistantChatResponse.fromJson(Map<String, dynamic> json) {
    final rawProducts = json['products'];
    final products = rawProducts is List
        ? rawProducts
            .whereType<Map<String, dynamic>>()
            .map(Product.fromJson)
            .toList()
        : const <Product>[];
    final reqJson = json['requirements'] as Map<String, dynamic>? ?? const {};
    final metaJson = json['metadata'] as Map<String, dynamic>? ?? const {};

    return AssistantChatResponse(
      sessionId: json['session_id']?.toString() ?? '',
      message: json['message'] as String? ?? '',
      intent: json['intent'] as String? ?? 'unsupported',
      requirements: AssistantRequirements.fromJson(reqJson),
      requiresClarification: json['requires_clarification'] as bool? ?? false,
      clarificationQuestion: json['clarification_question'] as String?,
      products: products,
      metadata: AssistantMetadata.fromJson(metaJson),
    );
  }
}

double? _parseNum(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw);
  return null;
}
