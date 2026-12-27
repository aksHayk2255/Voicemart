import 'package:material_ui/material_ui.dart';

import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/order.dart';
import '../widgets/accessible_button.dart';

/// Displays complete order details, item snapshots, payment status, and cancellation control.
class OrderDetailsScreen extends StatefulWidget {
  const OrderDetailsScreen({super.key, required this.order});

  final DemoOrder order;

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  late DemoOrder _order;
  bool _loading = false;
  bool _cancelling = false;
  bool _loadedRemote = false;

  @override
  void initState() {
    super.initState();
    _order = widget.order;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedRemote && !_order.isDemoData && _order.uuid != null) {
      _loadedRemote = true;
      final appState = AppStateScope.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        setState(() => _loading = true);
        final refreshed = await appState.loadOrderDetails(_order);
        if (!mounted) return;
        setState(() {
          if (refreshed != null) _order = refreshed;
          _loading = false;
        });
      });
    }
  }

  Future<void> _confirmAndCancel() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel Order?'),
        content: Text(
          'Cancel order ${_order.id} for ${Formatters.inr(_order.totalAmount)}? Reserved stock will be restored.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep Order'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm Cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancelling = true);
    final updated = await appState.cancelBackendOrder(
      _order,
      reason: 'Cancelled by user in mobile app',
    );
    if (!mounted) return;
    setState(() {
      if (updated != null) _order = updated;
      _cancelling = false;
    });

    final msg = updated != null
        ? 'Order ${updated.id} has been cancelled.'
        : (appState.checkoutError ?? 'Unable to cancel order.');
    if (appState.isBlindMode) {
      voice.speak(msg, context: context);
    } else {
      voice.announceForTalkBack(context, msg);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = VoiceServiceScope.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text('Order ${_order.id}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_loading) const LinearProgressIndicator(minHeight: 3),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(_order.id, style: textTheme.titleLarge),
                        ),
                        Chip(
                          label: Text(_order.status),
                          backgroundColor: scheme.secondaryContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Payment Method: ${_order.paymentMethod.displayName}',
                      style: textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Payment Status: ${_order.paymentStatusLabel}',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Delivery To: ${_order.recipientName}, ${_order.deliveryAddress}',
                      style: textTheme.bodyMedium,
                    ),
                    if (_order.notes != null && _order.notes!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text('Note: ${_order.notes}', style: textTheme.bodySmall),
                    ],
                    const Divider(height: 22),
                    Semantics(
                      header: true,
                      child: Text('Items', style: textTheme.titleMedium),
                    ),
                    const SizedBox(height: 8),
                    ..._order.items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${item.product.name} × ${item.quantity}',
                                style: textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              Formatters.inr(item.lineTotal),
                              style: textTheme.labelLarge,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 22),
                    if (_order.discount > 0 && _order.subtotal != null) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Subtotal'),
                          Text(Formatters.inr(_order.subtotal!)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Discount'),
                          Text('-${Formatters.inr(_order.discount)}'),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total Amount', style: textTheme.titleMedium),
                        Text(
                          Formatters.inr(_order.totalAmount),
                          style: textTheme.headlineSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            AccessibleButton(
              label: 'Read Order Details Aloud',
              icon: Icons.volume_up_rounded,
              isPrimary: false,
              onPressed: () => voice.speak(
                'Order ${_order.id}, status ${_order.status}, ${_order.totalUnits} items totaling ${Formatters.inr(_order.totalAmount)}. ${_order.paymentStatusLabel}. Delivering to ${_order.recipientName} at ${_order.deliveryAddress}.',
                context: context,
              ),
            ),
            if (_order.canCancel) ...[
              const SizedBox(height: 12),
              AccessibleButton(
                label: _cancelling ? 'Cancelling Order...' : 'Cancel Order',
                icon: Icons.cancel_outlined,
                isPrimary: false,
                onPressed: _cancelling ? null : _confirmAndCancel,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
