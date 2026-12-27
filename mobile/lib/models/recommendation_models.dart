import 'product.dart';

double? _toDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

class RecommendationSourceCitation {
  const RecommendationSourceCitation({
    required this.title,
    required this.source,
    required this.sourceType,
    required this.snippet,
  });

  final String title;
  final String source;
  final String sourceType;
  final String snippet;

  factory RecommendationSourceCitation.fromJson(Map<String, dynamic> json) {
    return RecommendationSourceCitation(
      title: json['title'] as String? ?? '',
      source: json['source'] as String? ?? 'VoiceMart Catalog',
      sourceType: json['source_type'] as String? ?? 'verified_catalog',
      snippet: json['snippet'] as String? ?? '',
    );
  }
}

class RecommendedProductItem {
  const RecommendedProductItem({
    required this.product,
    required this.matchReason,
    this.relevantSpecifications = const {},
    this.missingSpecifications = const [],
    this.knownLimitations = const [],
    this.alternatives = const [],
    this.sources = const [],
    this.confidence = 'medium',
    this.similarityScore = 0.0,
    this.personalizationApplied = false,
  });

  final Product product;
  final String matchReason;
  final Map<String, String> relevantSpecifications;
  final List<String> missingSpecifications;
  final List<String> knownLimitations;
  final List<Product> alternatives;
  final List<RecommendationSourceCitation> sources;
  final String confidence;
  final double similarityScore;
  final bool personalizationApplied;

  String get conciseSpokenSummary {
    final specsMissing = missingSpecifications.isNotEmpty
        ? ' Note: detailed ${missingSpecifications.take(2).join(' and ')} specifications are unavailable.'
        : '';
    return '${product.name} costs ₹${product.effectivePriceInr.round()}, currently ${product.availability}. '
        '$matchReason$specsMissing';
  }

  factory RecommendedProductItem.fromJson(Map<String, dynamic> json) {
    final prodMap = (json['product'] ?? json['recommended_product']) as Map<String, dynamic>?;
    final product = prodMap != null
        ? Product.fromJson(prodMap)
        : Product(
            id: json['product_id']?.toString() ?? '',
            name: json['product_name'] as String? ?? 'Recommended Product',
            category: 'General',
            description: json['reason'] as String? ?? json['match_reason'] as String? ?? '',
            priceInr: _toDouble(json['current_price']) ?? 0,
            imageKey: 'product',
            specifications: const {},
            features: const [],
            availability: json['availability'] as String? ?? 'In Stock',
            isDemoData: false,
          );

    final rawSpecs = json['relevant_specifications'];
    final specs = <String, String>{};
    if (rawSpecs is Map) {
      rawSpecs.forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          specs[k.toString()] = v.toString();
        }
      });
    }

    final rawAlts = json['alternatives'];
    final alts = rawAlts is List
        ? rawAlts
            .whereType<Map<String, dynamic>>()
            .map(Product.fromJson)
            .toList()
        : const <Product>[];

    final rawSources = json['sources'];
    final sources = rawSources is List
        ? rawSources
            .whereType<Map<String, dynamic>>()
            .map(RecommendationSourceCitation.fromJson)
            .toList()
        : const <RecommendationSourceCitation>[];

    return RecommendedProductItem(
      product: product,
      matchReason: json['match_reason'] as String? ?? json['reason'] as String? ?? '',
      relevantSpecifications: specs,
      missingSpecifications: (json['missing_specifications'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      knownLimitations: (json['known_limitations'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      alternatives: alts,
      sources: sources,
      confidence: json['confidence'] as String? ?? 'medium',
      similarityScore: _toDouble(json['similarity_score']) ?? 0.0,
      personalizationApplied: json['personalization_applied'] as bool? ?? false,
    );
  }
}

class RecommendationFeedResult {
  const RecommendationFeedResult({
    this.query,
    this.items = const [],
    this.alternatives = const [],
    this.generalNotices = const [],
    this.retrievalSource = 'faiss',
    required this.explanation,
    this.explanationSource = 'deterministic_grounded',
    this.personalizationUsed = false,
  });

  final String? query;
  final List<RecommendedProductItem> items;
  final List<Product> alternatives;
  final List<String> generalNotices;
  final String retrievalSource;
  final String explanation;
  final String explanationSource;
  final bool personalizationUsed;

  factory RecommendationFeedResult.fromJson(Map<String, dynamic> json) {
    final items = (json['items'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(RecommendedProductItem.fromJson)
            .toList() ??
        const <RecommendedProductItem>[];
    final alts = (json['alternatives'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(Product.fromJson)
            .toList() ??
        const <Product>[];
    return RecommendationFeedResult(
      query: json['query'] as String?,
      items: items,
      alternatives: alts,
      generalNotices: (json['general_notices'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      retrievalSource: json['retrieval_source'] as String? ?? 'faiss',
      explanation: json['explanation'] as String? ?? '',
      explanationSource:
          json['explanation_source'] as String? ?? 'deterministic_grounded',
      personalizationUsed: json['personalization_used'] as bool? ?? false,
    );
  }
}

class ProductExplanation {
  const ProductExplanation({
    required this.productId,
    required this.productName,
    required this.currentPriceInr,
    required this.availability,
    required this.whyRecommended,
    this.relevantSpecifications = const {},
    this.missingSpecifications = const [],
    this.knownLimitations = const [],
    this.sources = const [],
    this.alternatives = const [],
    this.confidence = 'medium',
    this.explanationSource = 'deterministic_grounded',
  });

  final String productId;
  final String productName;
  final double currentPriceInr;
  final String availability;
  final String whyRecommended;
  final Map<String, String> relevantSpecifications;
  final List<String> missingSpecifications;
  final List<String> knownLimitations;
  final List<RecommendationSourceCitation> sources;
  final List<Product> alternatives;
  final String confidence;
  final String explanationSource;

  factory ProductExplanation.fromJson(Map<String, dynamic> json) {
    final rawSpecs = json['relevant_specifications'];
    final specs = <String, String>{};
    if (rawSpecs is Map) {
      rawSpecs.forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          specs[k.toString()] = v.toString();
        }
      });
    }
    return ProductExplanation(
      productId: json['product_id']?.toString() ?? '',
      productName: json['product_name'] as String? ?? '',
      currentPriceInr: _toDouble(json['current_price']) ?? 0,
      availability: json['availability'] as String? ?? 'In Stock',
      whyRecommended: json['why_recommended'] as String? ?? '',
      relevantSpecifications: specs,
      missingSpecifications: (json['missing_specifications'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      knownLimitations: (json['known_limitations'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      sources: (json['sources'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(RecommendationSourceCitation.fromJson)
              .toList() ??
          const [],
      alternatives: (json['alternatives'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Product.fromJson)
              .toList() ??
          const [],
      confidence: json['confidence'] as String? ?? 'medium',
      explanationSource:
          json['explanation_source'] as String? ?? 'deterministic_grounded',
    );
  }
}

class RecommendationPreferencesModel {
  const RecommendationPreferencesModel({
    this.preferredCategories = const [],
    this.preferredBrands = const [],
    this.typicalBudget,
    this.personalizationEnabled = true,
    this.previouslyViewedCategories = const [],
    this.purchasedCategories = const [],
  });

  final List<String> preferredCategories;
  final List<String> preferredBrands;
  final double? typicalBudget;
  final bool personalizationEnabled;
  final List<String> previouslyViewedCategories;
  final List<String> purchasedCategories;

  factory RecommendationPreferencesModel.fromJson(Map<String, dynamic> json) {
    final signals = json['contextual_signals'] is Map<String, dynamic>
        ? json['contextual_signals'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return RecommendationPreferencesModel(
      preferredCategories: (json['preferred_categories'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      preferredBrands: (json['preferred_brands'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      typicalBudget: _toDouble(json['typical_budget']),
      personalizationEnabled:
          json['personalization_enabled'] as bool? ?? true,
      previouslyViewedCategories:
          (signals['previously_viewed_categories'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [],
      purchasedCategories: (signals['purchased_categories'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}
