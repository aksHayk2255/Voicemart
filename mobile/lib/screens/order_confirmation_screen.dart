import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/order.dart';
import '../widgets/accessible_button.dart';
import '../widgets/voice_command_bar.dart';

/// Order Confirmation screen summarizing completed demonstration order details.
class OrderConfirmationScreen extends StatefulWidget {
  const OrderConfirmationScreen({super.key, this.order});

  final DemoOrder? order;

  @override
  State<OrderConfirmationScreen> createState() =>
      _OrderConfirmationScreenState();
}

class _OrderConfirmationScreenState extends State<OrderConfirmationScreen> {
  bool _announced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_announced) {
      _announced = true;
      final appState = AppStateScope.of(context);
      final voice = VoiceServiceScope.of(context);
      final DemoOrder? order =
          widget.order ?? (appState.orders.isNotEmpty ? appState.orders.first : null);
      if (order != null && appState.isBlindMode && appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          voice.announceScreenTransition(
            context,
            'Order ${order.id} confirmed! Total ${Formatters.inr(order.totalAmount)} via ${order.paymentMethod.displayName}. '
            'Say view order history, back to home, or repeat.',
            autoSpeakScreens: appState.autoSpeakScreens,
          );
        });
      }
    }
  }

  String _confirmationSummary(DemoOrder? order) {
    if (order == null) {
      return 'Order confirmation screen. Say view order history or back to home.';
    }
    return 'Order ${order.id} confirmed for ${Formatters.inr(order.totalAmount)} via ${order.paymentMethod.displayName}. '
        'Delivering to ${order.recipientName} at ${order.deliveryAddress}. '
        'Say view order history or continue shopping.';
  }

  Future<void> _handleConfirmationVoiceCommand(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    DemoOrder? order,
    String transcript,
  ) async {
    final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
      context,
      appState,
      voice,
      transcript,
      screenSummary: _confirmationSummary(order),
      helpText:
          'Your order is confirmed. Say repeat, view order history, or continue shopping.',
    );
    if (handledNav || !context.mounted) return;

    final parsed = await appState.executeVoiceCommandAsync(transcript);
    if (!context.mounted) return;
    await voice.speak(parsed.spokenReply, context: context);
    if (parsed.suggestedRoute != null && context.mounted) {
      Navigator.pushNamed(context, parsed.suggestedRoute!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final DemoOrder? order =
        widget.order ?? (appState.orders.isNotEmpty ? appState.orders.first : null);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Order Confirmation')),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: _confirmationSummary(order),
              onTranscript: (text) => _handleConfirmationVoiceCommand(
                context,
                appState,
                voice,
                order,
                text,
              ),
            )
          : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: ExcludeSemantics(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.green.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 48,
                    color: Colors.green.shade800,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                'Order Confirmed!',
                style: textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              order != null && !order.isDemoData
                  ? 'Your order has been placed successfully and saved to your VoiceMart AI account.'
                  : 'Thank you for shopping with VoiceMart AI. Your demonstration order has been recorded locally.',
              style: textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            if (order != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Order ID: ${order.id}', style: textTheme.titleLarge),
                      const SizedBox(height: 6),
                      Text(
                        'Payment Method: ${order.paymentMethod.displayName}',
                        style: textTheme.bodyLarge,
                      ),
                      if (!order.isDemoData) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Payment Status: ${order.paymentStatusLabel}',
                          style: textTheme.bodyMedium,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        'Delivery To: ${order.recipientName}, ${order.deliveryAddress}',
                        style: textTheme.bodyMedium,
                      ),
                      const Divider(height: 22),
                      Text('Purchased Products', style: textTheme.titleMedium),
                      const SizedBox(height: 8),
                      ...order.items.map(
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text('Total Amount', style: textTheme.titleMedium),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            Formatters.inr(order.totalAmount),
                            style: textTheme.headlineMedium?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (order != null) ...[
              const SizedBox(height: 14),
              AccessibleButton(
                label: 'Read Order Confirmation Aloud',
                icon: Icons.volume_up_rounded,
                semanticHint:
                    'Speaks your order ID, payment method, and total amount',
                isPrimary: false,
                onPressed: () => VoiceServiceScope.of(context).speak(
                  'Order ${order.id} confirmed for ${Formatters.inr(order.totalAmount)} via ${order.paymentMethod.displayName}. Delivering to ${order.recipientName}.',
                  context: context,
                ),
              ),
            ],
            const SizedBox(height: 22),
            AccessibleButton(
              label: 'View Order History',
              icon: Icons.receipt_long_rounded,
              onPressed: () => Navigator.pushReplacementNamed(
                context,
                AppConstants.routeOrderHistory,
              ),
            ),
            const SizedBox(height: 12),
            AccessibleButton(
              label: 'Back to Home',
              icon: Icons.home_outlined,
              isPrimary: false,
              onPressed: () => Navigator.pushNamedAndRemoveUntil(
                context,
                AppConstants.routeHome,
                (route) => false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
