import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/order.dart';
import '../widgets/demo_banner.dart';

/// Order History screen displaying PostgreSQL orders (when signed in) or demo orders offline.
class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  bool _syncedRemote = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    if (!_syncedRemote && appState.isAuthenticated) {
      _syncedRemote = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) appState.loadOrders();
      });
    }
  }

  String _formatDate(DateTime date) {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final orders = appState.orders;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Order History')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => appState.loadOrders(),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (appState.isLoadingOrders) ...[
                  const LinearProgressIndicator(minHeight: 3),
                  const SizedBox(height: 12),
                ],
                if (appState.usingDemoOrdersFallback) ...[
                  const DemoDataBanner(
                    message:
                        'Guest Orders: Sign in to view all saved orders across devices.',
                  ),
                  const SizedBox(height: 14),
                ],
                if (orders.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'You have not placed any orders yet.',
                        style: textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ...orders.map(
                  (order) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              container: true,
                              label:
                                  'Order ${order.id}, ${order.status}, date ${_formatDate(order.createdAt)}, ${order.paymentMethod.displayName}, total ${Formatters.inr(order.totalAmount)}',
                              excludeSemantics: true,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        order.id,
                                        style: textTheme.titleLarge,
                                      ),
                                      Chip(
                                        label: Text(order.status),
                                        backgroundColor:
                                            scheme.secondaryContainer,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Date: ${_formatDate(order.createdAt)} • ${order.paymentMethod.displayName}',
                                    style: textTheme.bodyMedium,
                                  ),
                                  const Divider(height: 18),
                                  ...order.items.map(
                                    (item) => Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${item.product.name} × ${item.quantity}',
                                              style: textTheme.bodyMedium,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            Formatters.inr(item.lineTotal),
                                            style: textTheme.labelLarge,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 18),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Total: ${Formatters.inr(order.totalAmount)}',
                                  style: textTheme.titleMedium?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Semantics(
                                      button: true,
                                      label: 'Read order ${order.id} aloud',
                                      excludeSemantics: true,
                                      child: OutlinedButton.icon(
                                        onPressed: () => voice.speak(
                                          'Order ${order.id}, ${order.status}, ${order.totalUnits} items, total ${Formatters.inr(order.totalAmount)}.',
                                          context: context,
                                        ),
                                        icon: const Icon(
                                          Icons.volume_up_rounded,
                                        ),
                                        label: const Text('Read Aloud'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Semantics(
                                      button: true,
                                      label:
                                          'View details for order ${order.id}',
                                      excludeSemantics: true,
                                      child: FilledButton.tonal(
                                        onPressed: () => Navigator.pushNamed(
                                          context,
                                          AppConstants.routeOrderDetails,
                                          arguments: order,
                                        ),
                                        child: const Text('Details'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
