import '../models/cart_item.dart';
import '../models/order.dart';
import 'demo_catalog.dart';

/// Local Phase 2 demonstration order history.
class DemoOrders {
  DemoOrders._();

  static List<DemoOrder> initialOrders() {
    return [
      DemoOrder(
        id: 'VM-DEMO-1042',
        items: [
          CartItem(product: DemoCatalog.byId('appl-scale-01'), quantity: 1),
          CartItem(product: DemoCatalog.byId('acc-cable-01'), quantity: 2),
        ],
        totalAmount: 2848,
        paymentMethod: PaymentMethod.cashOnDelivery,
        recipientName: 'Aarav Sharma',
        phoneNumber: '+91 98765 43210',
        deliveryAddress: '42 Indiranagar 100 Feet Road, Bengaluru 560038',
        status: 'Delivered (Demo)',
        createdAt: DateTime(2026, 12, 10, 14, 30),
      ),
      DemoOrder(
        id: 'VM-DEMO-1038',
        items: [
          CartItem(product: DemoCatalog.byId('elec-headphone-01'), quantity: 1),
        ],
        totalAmount: 3999,
        paymentMethod: PaymentMethod.simulatedOnlinePayment,
        recipientName: 'Aarav Sharma',
        phoneNumber: '+91 98765 43210',
        deliveryAddress: '42 Indiranagar 100 Feet Road, Bengaluru 560038',
        status: 'Shipped (Demo)',
        createdAt: DateTime(2026, 12, 13, 18, 15),
      ),
    ];
  }
}
