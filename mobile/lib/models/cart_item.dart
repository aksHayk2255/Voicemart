import 'product.dart';

/// Shopping cart line item (backed by PostgreSQL `/api/v1/cart` when signed in).
class CartItem {
  const CartItem({
    required this.product,
    required this.quantity,
    this.cartItemId,
    this.backendUnitPrice,
  });

  final Product product;
  final int quantity;
  final String? cartItemId;
  final double? backendUnitPrice;

  double get unitPriceInr => backendUnitPrice ?? product.effectivePriceInr;

  double get lineTotal => unitPriceInr * quantity;

  CartItem copyWith({
    Product? product,
    int? quantity,
    String? cartItemId,
    double? backendUnitPrice,
  }) {
    return CartItem(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      cartItemId: cartItemId ?? this.cartItemId,
      backendUnitPrice: backendUnitPrice ?? this.backendUnitPrice,
    );
  }

  factory CartItem.fromJson(Map<String, dynamic> json) {
    final rawProduct = json['product'];
    final product = rawProduct is Map<String, dynamic>
        ? Product.fromJson(rawProduct)
        : Product(
            id: json['product_id']?.toString() ?? '',
            name: 'Catalog Item',
            category: 'General',
            description: '',
            priceInr: _parseMoney(json['unit_price']),
            imageKey: 'product',
            specifications: const {},
            features: const [],
            isDemoData: false,
          );

    return CartItem(
      cartItemId: json['id']?.toString(),
      product: product,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      backendUnitPrice: _parseMoney(json['unit_price']),
    );
  }
}

/// Server-computed cart payload returned by `/api/v1/cart`.
class CartSnapshot {
  const CartSnapshot({
    required this.cartId,
    required this.items,
    required this.itemCount,
    required this.distinctItems,
    required this.subtotal,
    required this.discount,
    required this.totalAmount,
    this.currency = 'INR',
    this.unavailableItems = const [],
  });

  final String cartId;
  final List<CartItem> items;
  final int itemCount;
  final int distinctItems;
  final double subtotal;
  final double discount;
  final double totalAmount;
  final String currency;
  final List<String> unavailableItems;

  factory CartSnapshot.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(CartItem.fromJson)
            .toList()
        : const <CartItem>[];

    final summary = json['summary'] as Map<String, dynamic>? ?? const {};
    final rawUnavailable = summary['unavailable_items'];
    final unavailable = rawUnavailable is List
        ? rawUnavailable.map((e) => e.toString()).toList()
        : const <String>[];

    return CartSnapshot(
      cartId: json['id']?.toString() ?? summary['cart_id']?.toString() ?? '',
      items: items,
      itemCount: (summary['item_count'] as num?)?.toInt() ??
          items.fold<int>(0, (s, i) => s + i.quantity),
      distinctItems:
          (summary['distinct_items'] as num?)?.toInt() ?? items.length,
      subtotal: _parseMoney(summary['subtotal']),
      discount: _parseMoney(summary['discount']),
      totalAmount: _parseMoney(summary['total_amount']),
      currency: summary['currency'] as String? ?? 'INR',
      unavailableItems: unavailable,
    );
  }
}

double _parseMoney(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw) ?? 0;
  return 0;
}
