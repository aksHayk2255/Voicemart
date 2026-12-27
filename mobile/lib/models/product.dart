import '../core/utils/formatters.dart';

/// Product model supporting both live PostgreSQL API payloads and local demo fallback.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.priceInr,
    required this.imageKey,
    required this.specifications,
    required this.features,
    this.sku,
    this.brand,
    this.categoryId,
    this.discountPriceInr,
    this.rating,
    this.reviewCount = 0,
    this.stockQuantity = 10,
    this.imageUrl,
    this.availability = 'In Stock',
    this.isAvailableFlag,
    this.isFeatured = false,
    this.isRecommended = false,
    this.isDemoData = true,
    this.backendSpokenSummary,
  });

  final String id;
  final String? sku;
  final String name;
  final String? brand;
  final String category;
  final String? categoryId;
  final String description;
  final double priceInr;
  final double? discountPriceInr;
  final double? rating;
  final int reviewCount;
  final int stockQuantity;
  final String? imageUrl;
  final String imageKey;
  final Map<String, String> specifications;
  final List<String> features;
  final String availability;
  final bool? isAvailableFlag;
  final bool isFeatured;
  final bool isRecommended;
  final bool isDemoData;
  final String? backendSpokenSummary;

  double get effectivePriceInr =>
      (discountPriceInr != null && discountPriceInr! < priceInr)
          ? discountPriceInr!
          : priceInr;

  bool get hasDiscount =>
      discountPriceInr != null && discountPriceInr! < priceInr;

  bool get isAvailable =>
      isAvailableFlag ?? availability.toLowerCase().contains('in stock');

  String get spokenSummary {
    if (backendSpokenSummary != null && backendSpokenSummary!.trim().isNotEmpty) {
      return backendSpokenSummary!;
    }
    final brandPart =
        (brand != null && brand!.trim().isNotEmpty) ? ' by $brand' : '';
    final pricePart = Formatters.inr(effectivePriceInr);
    final discountPart = hasDiscount
        ? ' (discounted from ${Formatters.inr(priceInr)})'
        : '';
    final availPart = isAvailable ? 'Currently available' : 'Out of stock';
    final ratingPart = rating != null
        ? ' Rated ${rating!.toStringAsFixed(1)} out of 5.'
        : '';
    return '$name$brandPart in $category. Priced at $pricePart$discountPart.$ratingPart $availPart. $description';
  }

  /// Parses a `ProductRead` JSON payload returned by `/api/v1/products`.
  factory Product.fromJson(Map<String, dynamic> json) {
    final categoryJson = json['category'];
    String categoryName = 'General';
    String? categoryId = json['category_id']?.toString();
    if (categoryJson is Map<String, dynamic>) {
      categoryName = categoryJson['name'] as String? ?? categoryName;
      categoryId ??= categoryJson['id']?.toString();
    }

    final rawAttributes = json['attributes'];
    final Map<String, String> specs = {};
    final List<String> features = [];
    String imageKey = 'product';
    if (rawAttributes is Map<String, dynamic>) {
      final rawSpecs = rawAttributes['specifications'];
      if (rawSpecs is Map) {
        for (final entry in rawSpecs.entries) {
          specs[entry.key.toString()] = entry.value.toString();
        }
      }
      final rawFeatures = rawAttributes['features'];
      if (rawFeatures is List) {
        for (final item in rawFeatures) {
          features.add(item.toString());
        }
      }
      if (rawAttributes['image_key'] is String) {
        imageKey = rawAttributes['image_key'] as String;
      }
    }

    final double regularPrice = _parseMoney(json['price']);
    final double? discountPrice = json['discount_price'] != null
        ? _parseMoney(json['discount_price'])
        : null;

    return Product(
      id: json['id']?.toString() ?? '',
      sku: json['sku'] as String?,
      name: json['name'] as String? ?? 'Unnamed Product',
      brand: json['brand'] as String?,
      category: categoryName,
      categoryId: categoryId,
      description: json['description'] as String? ?? '',
      priceInr: regularPrice,
      discountPriceInr: discountPrice,
      rating: (json['rating'] as num?)?.toDouble(),
      reviewCount: (json['review_count'] as num?)?.toInt() ?? 0,
      stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
      imageUrl: json['image_url'] as String?,
      imageKey: imageKey,
      specifications: specs,
      features: features,
      availability: json['availability_status'] as String? ?? 'In Stock',
      isAvailableFlag: json['is_available'] as bool?,
      isFeatured: json['is_featured'] as bool? ?? false,
      isRecommended: json['is_featured'] as bool? ?? false,
      isDemoData: false,
      backendSpokenSummary: json['spoken_summary'] as String?,
    );
  }

  static double _parseMoney(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? 0;
    return 0;
  }
}
