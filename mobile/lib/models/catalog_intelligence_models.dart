double _parseDouble(dynamic value, {double fallback = 0}) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

double? _parseNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

List<String> _parseStringList(dynamic raw) {
  if (raw is List) {
    return raw.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
  }
  return const [];
}

class ProductVariantModel {
  const ProductVariantModel({
    required this.id,
    required this.sku,
    required this.variantName,
    this.color,
    this.size,
    required this.price,
    this.discountPrice,
    required this.stockQuantity,
    this.isActive = true,
  });

  final String id;
  final String sku;
  final String variantName;
  final String? color;
  final String? size;
  final double price;
  final double? discountPrice;
  final int stockQuantity;
  final bool isActive;

  double get effectivePrice =>
      discountPrice != null && discountPrice! < price ? discountPrice! : price;

  factory ProductVariantModel.fromJson(Map<String, dynamic> json) {
    return ProductVariantModel(
      id: (json['id'] ?? '').toString(),
      sku: (json['sku'] ?? '').toString(),
      variantName: (json['variant_name'] ?? '').toString(),
      color: json['color']?.toString(),
      size: json['size']?.toString(),
      price: _parseDouble(json['price']),
      discountPrice: _parseNullableDouble(json['discount_price']),
      stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
      isActive: json['is_active'] != false,
    );
  }
}

class PriceFreshnessInfo {
  const PriceFreshnessInfo({
    required this.status,
    required this.isFresh,
    required this.isLiveClaimAllowed,
    this.ageMinutes,
    required this.ttlMinutes,
    this.lastObservedAt,
    this.source,
    required this.notice,
  });

  final String status; // "fresh" | "stale" | "unverified"
  final bool isFresh;
  final bool isLiveClaimAllowed;
  final int? ageMinutes;
  final int ttlMinutes;
  final DateTime? lastObservedAt;
  final String? source;
  final String notice;

  factory PriceFreshnessInfo.fromJson(Map<String, dynamic> json) {
    return PriceFreshnessInfo(
      status: (json['status'] ?? 'unverified').toString(),
      isFresh: json['is_fresh'] == true,
      isLiveClaimAllowed: json['is_live_claim_allowed'] == true,
      ageMinutes: (json['age_minutes'] as num?)?.toInt(),
      ttlMinutes: (json['ttl_minutes'] as num?)?.toInt() ?? 1440,
      lastObservedAt: json['last_observed_at'] != null
          ? DateTime.tryParse(json['last_observed_at'].toString())
          : null,
      source: json['source']?.toString(),
      notice: (json['notice'] ?? '').toString(),
    );
  }
}

class PriceObservationModel {
  const PriceObservationModel({
    required this.id,
    required this.price,
    this.previousPrice,
    this.discountPrice,
    required this.stockQuantity,
    required this.availabilityStatus,
    required this.source,
    required this.isAuthorizedSource,
    required this.observedAt,
  });

  final String id;
  final double price;
  final double? previousPrice;
  final double? discountPrice;
  final int stockQuantity;
  final String availabilityStatus;
  final String source;
  final bool isAuthorizedSource;
  final DateTime observedAt;

  factory PriceObservationModel.fromJson(Map<String, dynamic> json) {
    return PriceObservationModel(
      id: (json['id'] ?? '').toString(),
      price: _parseDouble(json['price']),
      previousPrice: _parseNullableDouble(json['previous_price']),
      discountPrice: _parseNullableDouble(json['discount_price']),
      stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
      availabilityStatus: (json['availability_status'] ?? 'in_stock').toString(),
      source: (json['source'] ?? '').toString(),
      isAuthorizedSource: json['is_authorized_source'] != false,
      observedAt: DateTime.tryParse((json['observed_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class ProductPriceHistory {
  const ProductPriceHistory({
    required this.productId,
    required this.productName,
    required this.currentPrice,
    required this.effectivePrice,
    this.previousPrice,
    this.discountAmount,
    this.priceChange,
    required this.availabilityStatus,
    required this.freshness,
    this.observations = const [],
  });

  final String productId;
  final String productName;
  final double currentPrice;
  final double effectivePrice;
  final double? previousPrice;
  final double? discountAmount;
  final double? priceChange;
  final String availabilityStatus;
  final PriceFreshnessInfo freshness;
  final List<PriceObservationModel> observations;

  factory ProductPriceHistory.fromJson(Map<String, dynamic> json) {
    final obsRaw = json['observations'];
    return ProductPriceHistory(
      productId: (json['product_id'] ?? '').toString(),
      productName: (json['product_name'] ?? '').toString(),
      currentPrice: _parseDouble(json['current_price']),
      effectivePrice: _parseDouble(json['effective_price']),
      previousPrice: _parseNullableDouble(json['previous_price']),
      discountAmount: _parseNullableDouble(json['discount_amount']),
      priceChange: _parseNullableDouble(json['price_change']),
      availabilityStatus: (json['availability_status'] ?? 'in_stock').toString(),
      freshness: PriceFreshnessInfo.fromJson(
        json['freshness'] is Map<String, dynamic>
            ? json['freshness'] as Map<String, dynamic>
            : const {},
      ),
      observations: obsRaw is List
          ? obsRaw
              .whereType<Map<String, dynamic>>()
              .map(PriceObservationModel.fromJson)
              .toList()
          : const [],
    );
  }
}

class ProductReviewSummaryModel {
  const ProductReviewSummaryModel({
    required this.productId,
    required this.hasVerifiedReviews,
    required this.dataStatus,
    this.averageRating,
    this.reviewCount = 0,
    this.positiveThemes = const [],
    this.negativeThemes = const [],
    this.commonComplaints = const [],
    this.verifiedSource,
    this.generatedSummary,
    required this.notice,
  });

  final String productId;
  final bool hasVerifiedReviews;
  final String dataStatus;
  final double? averageRating;
  final int reviewCount;
  final List<String> positiveThemes;
  final List<String> negativeThemes;
  final List<String> commonComplaints;
  final String? verifiedSource;
  final String? generatedSummary;
  final String notice;

  factory ProductReviewSummaryModel.fromJson(Map<String, dynamic> json) {
    return ProductReviewSummaryModel(
      productId: (json['product_id'] ?? '').toString(),
      hasVerifiedReviews: json['has_verified_reviews'] == true,
      dataStatus: (json['data_status'] ?? 'unavailable').toString(),
      averageRating: _parseNullableDouble(json['average_rating']),
      reviewCount: (json['review_count'] as num?)?.toInt() ?? 0,
      positiveThemes: _parseStringList(json['positive_themes']),
      negativeThemes: _parseStringList(json['negative_themes']),
      commonComplaints: _parseStringList(json['common_complaints']),
      verifiedSource: json['verified_source']?.toString(),
      generatedSummary: json['generated_summary']?.toString(),
      notice: (json['notice'] ?? '').toString(),
    );
  }
}

class ProductIntelligence {
  const ProductIntelligence({
    required this.productId,
    required this.sku,
    required this.name,
    this.brand,
    this.category,
    required this.price,
    required this.effectivePrice,
    this.discountPrice,
    required this.availabilityStatus,
    required this.stockQuantity,
    required this.sourceProvenance,
    this.specifications = const {},
    this.missingSpecifications = const [],
    this.completenessScore = 0,
    this.features = const [],
    this.knownLimitations = const [],
    this.variants = const [],
    required this.freshness,
    required this.reviewSummary,
  });

  final String productId;
  final String sku;
  final String name;
  final String? brand;
  final String? category;
  final double price;
  final double effectivePrice;
  final double? discountPrice;
  final String availabilityStatus;
  final int stockQuantity;
  final String sourceProvenance;
  final Map<String, String> specifications;
  final List<String> missingSpecifications;
  final double completenessScore;
  final List<String> features;
  final List<String> knownLimitations;
  final List<ProductVariantModel> variants;
  final PriceFreshnessInfo freshness;
  final ProductReviewSummaryModel reviewSummary;

  factory ProductIntelligence.fromJson(Map<String, dynamic> json) {
    final specs = <String, String>{};
    if (json['specifications'] is Map) {
      (json['specifications'] as Map).forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          specs[k.toString()] = v.toString();
        }
      });
    }
    final rawVariants = json['variants'];
    return ProductIntelligence(
      productId: (json['product_id'] ?? '').toString(),
      sku: (json['sku'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      brand: json['brand']?.toString(),
      category: json['category']?.toString(),
      price: _parseDouble(json['price']),
      effectivePrice: _parseDouble(json['effective_price']),
      discountPrice: _parseNullableDouble(json['discount_price']),
      availabilityStatus: (json['availability_status'] ?? 'in_stock').toString(),
      stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
      sourceProvenance: (json['source_provenance'] ?? 'postgresql').toString(),
      specifications: specs,
      missingSpecifications: _parseStringList(json['missing_specifications']),
      completenessScore: _parseDouble(json['completeness_score']),
      features: _parseStringList(json['features']),
      knownLimitations: _parseStringList(json['known_limitations']),
      variants: rawVariants is List
          ? rawVariants
              .whereType<Map<String, dynamic>>()
              .map(ProductVariantModel.fromJson)
              .toList()
          : const [],
      freshness: PriceFreshnessInfo.fromJson(
        json['freshness'] is Map<String, dynamic>
            ? json['freshness'] as Map<String, dynamic>
            : const {},
      ),
      reviewSummary: ProductReviewSummaryModel.fromJson(
        json['review_summary'] is Map<String, dynamic>
            ? json['review_summary'] as Map<String, dynamic>
            : const {},
      ),
    );
  }
}

class ProductCompareEntryModel {
  const ProductCompareEntryModel({
    required this.productId,
    required this.sku,
    required this.name,
    this.brand,
    this.category,
    required this.price,
    required this.effectivePrice,
    required this.discountSavings,
    required this.availabilityStatus,
    required this.stockQuantity,
    this.budgetFit,
    this.specifications = const {},
    this.missingSpecifications = const [],
    this.features = const [],
    this.knownLimitations = const [],
    required this.freshness,
    this.verifiedRating,
    this.verifiedReviewCount = 0,
  });

  final String productId;
  final String sku;
  final String name;
  final String? brand;
  final String? category;
  final double price;
  final double effectivePrice;
  final double discountSavings;
  final String availabilityStatus;
  final int stockQuantity;
  final String? budgetFit;
  final Map<String, String> specifications;
  final List<String> missingSpecifications;
  final List<String> features;
  final List<String> knownLimitations;
  final PriceFreshnessInfo freshness;
  final double? verifiedRating;
  final int verifiedReviewCount;

  factory ProductCompareEntryModel.fromJson(Map<String, dynamic> json) {
    final specs = <String, String>{};
    if (json['specifications'] is Map) {
      (json['specifications'] as Map).forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          specs[k.toString()] = v.toString();
        }
      });
    }
    return ProductCompareEntryModel(
      productId: (json['product_id'] ?? '').toString(),
      sku: (json['sku'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      brand: json['brand']?.toString(),
      category: json['category']?.toString(),
      price: _parseDouble(json['price']),
      effectivePrice: _parseDouble(json['effective_price']),
      discountSavings: _parseDouble(json['discount_savings']),
      availabilityStatus: (json['availability_status'] ?? 'in_stock').toString(),
      stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
      budgetFit: json['budget_fit']?.toString(),
      specifications: specs,
      missingSpecifications: _parseStringList(json['missing_specifications']),
      features: _parseStringList(json['features']),
      knownLimitations: _parseStringList(json['known_limitations']),
      freshness: PriceFreshnessInfo.fromJson(
        json['freshness'] is Map<String, dynamic>
            ? json['freshness'] as Map<String, dynamic>
            : const {},
      ),
      verifiedRating: _parseNullableDouble(json['verified_rating']),
      verifiedReviewCount: (json['verified_review_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ProductComparisonMatrix {
  const ProductComparisonMatrix({
    required this.comparedCount,
    this.budget,
    this.specKeys = const [],
    this.entries = const [],
    this.bestValueProductId,
    required this.summary,
  });

  final int comparedCount;
  final double? budget;
  final List<String> specKeys;
  final List<ProductCompareEntryModel> entries;
  final String? bestValueProductId;
  final String summary;

  factory ProductComparisonMatrix.fromJson(Map<String, dynamic> json) {
    final rawEntries = json['entries'];
    return ProductComparisonMatrix(
      comparedCount: (json['compared_count'] as num?)?.toInt() ?? 0,
      budget: _parseNullableDouble(json['budget']),
      specKeys: _parseStringList(json['spec_keys']),
      entries: rawEntries is List
          ? rawEntries
              .whereType<Map<String, dynamic>>()
              .map(ProductCompareEntryModel.fromJson)
              .toList()
          : const [],
      bestValueProductId: json['best_value_product_id']?.toString(),
      summary: (json['summary'] ?? '').toString(),
    );
  }
}
