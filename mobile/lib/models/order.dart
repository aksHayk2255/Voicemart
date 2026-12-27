import 'cart_item.dart';
import 'product.dart';

/// Supported checkout payment methods.
enum PaymentMethod {
  cashOnDelivery,
  simulatedOnlinePayment,
}

extension PaymentMethodLabels on PaymentMethod {
  String get apiValue => switch (this) {
        PaymentMethod.cashOnDelivery => 'cash_on_delivery',
        PaymentMethod.simulatedOnlinePayment => 'simulated_online_payment',
      };

  String get displayName => switch (this) {
        PaymentMethod.cashOnDelivery => 'Cash on Delivery',
        PaymentMethod.simulatedOnlinePayment => 'Simulated Online Payment',
      };

  String get subtitle => switch (this) {
        PaymentMethod.cashOnDelivery =>
          'Pay in cash or UPI upon doorstep delivery.',
        PaymentMethod.simulatedOnlinePayment =>
          'Simulated online confirmation only (no real money charged).',
      };

  static PaymentMethod fromApi(String? raw) {
    return raw == 'simulated_online_payment'
        ? PaymentMethod.simulatedOnlinePayment
        : PaymentMethod.cashOnDelivery;
  }
}

/// Customer order model supporting both PostgreSQL API orders and offline demo orders.
class DemoOrder {
  const DemoOrder({
    required this.id,
    required this.items,
    required this.totalAmount,
    required this.paymentMethod,
    required this.recipientName,
    required this.phoneNumber,
    required this.deliveryAddress,
    required this.status,
    required this.createdAt,
    this.uuid,
    this.subtotal,
    this.discount = 0,
    this.paymentStatus = 'pending',
    this.notes,
    this.isDemoData = true,
  });

  /// Human-readable order number (e.g., `VM-A1B2C3D4` or `VM-DEMO-1042`).
  final String id;
  final String? uuid;
  final List<CartItem> items;
  final double? subtotal;
  final double discount;
  final double totalAmount;
  final PaymentMethod paymentMethod;
  final String paymentStatus;
  final String recipientName;
  final String phoneNumber;
  final String deliveryAddress;
  final String status;
  final String? notes;
  final DateTime createdAt;
  final bool isDemoData;

  int get totalUnits =>
      items.fold<int>(0, (sum, item) => sum + item.quantity);

  bool get canCancel =>
      !isDemoData &&
      uuid != null &&
      status != 'cancelled' &&
      status != 'shipped' &&
      status != 'delivered';

  String get paymentStatusLabel => switch (paymentStatus) {
        'simulated_success' => 'Simulated Online Payment Success',
        'cod_pending' => 'Cash on Delivery Pending',
        'failed' => 'Payment Failed',
        _ => paymentStatus,
      };

  factory DemoOrder.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = <CartItem>[];
    if (rawItems is List) {
      for (final raw in rawItems.whereType<Map<String, dynamic>>()) {
        final unitPrice = _parseOrderMoney(raw['unit_price']);
        final prodName =
            raw['product_name_snapshot'] as String? ?? 'VoiceMart Product';
        items.add(
          CartItem(
            cartItemId: raw['id']?.toString(),
            quantity: (raw['quantity'] as num?)?.toInt() ?? 1,
            backendUnitPrice: unitPrice,
            product: Product(
              id: raw['product_id']?.toString() ?? '',
              name: prodName,
              category: 'Order Item',
              description: '',
              priceInr: unitPrice,
              imageKey: 'product',
              specifications: const {},
              features: const [],
              isDemoData: false,
            ),
          ),
        );
      }
    }

    final rawCreated = json['created_at'] as String?;
    final created = rawCreated != null
        ? (DateTime.tryParse(rawCreated) ?? DateTime.now())
        : DateTime.now();

    final orderStatus = (json['order_status'] ?? json['status'] ?? 'confirmed')
        .toString();

    return DemoOrder(
      uuid: json['id']?.toString(),
      id: (json['order_number'] ?? json['id'] ?? '').toString(),
      items: items,
      subtotal: json['subtotal'] != null
          ? _parseOrderMoney(json['subtotal'])
          : null,
      discount: _parseOrderMoney(json['discount']),
      totalAmount: _parseOrderMoney(json['total_amount']),
      paymentMethod:
          PaymentMethodLabels.fromApi(json['payment_method'] as String?),
      paymentStatus: json['payment_status'] as String? ?? 'pending',
      recipientName: json['recipient_name'] as String? ?? 'Customer',
      phoneNumber: json['phone_number'] as String? ?? '',
      deliveryAddress:
          (json['delivery_address'] ?? json['shipping_address'] ?? '')
              .toString(),
      status: orderStatus,
      notes: json['notes'] as String?,
      createdAt: created,
      isDemoData: false,
    );
  }
}

double _parseOrderMoney(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw) ?? 0;
  return 0;
}
