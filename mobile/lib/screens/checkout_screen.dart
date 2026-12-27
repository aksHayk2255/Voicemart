import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/order.dart';
import '../widgets/accessible_button.dart';
import '../widgets/accessible_text_field.dart';
import '../widgets/demo_banner.dart';
import '../widgets/voice_command_bar.dart';

/// Accessible Checkout screen with delivery details, payment selection, and spoken summary.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  PaymentMethod _paymentMethod = PaymentMethod.cashOnDelivery;
  bool _initializedDefaults = false;
  bool _awaitingVoiceConfirmation = false;
  late String _idempotencyKey;

  @override
  void initState() {
    super.initState();
    _idempotencyKey =
        'chk-${DateTime.now().microsecondsSinceEpoch}';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedDefaults) {
      _initializedDefaults = true;
      final appState = AppStateScope.of(context);
      final voice = VoiceServiceScope.of(context);
      _nameController.text = appState.userName ?? 'Aarav Sharma';
      _phoneController.text = appState.userPhone ?? '+91 98765 43210';
      _addressController.text =
          '42 Indiranagar 100 Feet Road, Bengaluru 560038';

      if (appState.isBlindMode && appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            voice.announceScreenTransition(
              context,
              _buildSpokenSummary(appState),
              autoSpeakScreens: appState.autoSpeakScreens,
            );
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  String _buildSpokenSummary(AppState appState) {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();
    return 'Checkout summary: ${appState.cartCount} ${appState.cartCount == 1 ? 'item' : 'items'} totaling ${Formatters.inr(appState.cartTotal)}. '
        'Recipient: ${name.isEmpty ? 'not set' : name}, phone: ${phone.isEmpty ? 'not set' : phone}, address: ${address.isEmpty ? 'not set' : address}. '
        'Payment method: ${_paymentMethod.displayName}. '
        'Say set name to, set phone to, set address to, cash on delivery, online payment, or place order.';
  }

  String? _extractAfterKeyword(String original, List<String> prefixes) {
    final lower = original.toLowerCase();
    for (final prefix in prefixes) {
      final idx = lower.indexOf(prefix);
      if (idx != -1) {
        final extracted = original.substring(idx + prefix.length).trim();
        if (extracted.isNotEmpty) return extracted;
      }
    }
    return null;
  }

  Future<void> _executeOrderCreation() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    final order = await appState.checkoutOrder(
      recipientName: _nameController.text,
      phoneNumber: _phoneController.text,
      deliveryAddress: _addressController.text,
      paymentMethod: _paymentMethod,
      idempotencyKey: _idempotencyKey,
    );

    if (!mounted) return;
    if (order == null) {
      final err = appState.checkoutError ?? 'Unable to complete checkout.';
      if (appState.isBlindMode) {
        voice.speak(err, context: context);
      } else {
        voice.announceForTalkBack(context, err);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      }
      return;
    }

    Navigator.pushReplacementNamed(
      context,
      AppConstants.routeOrderConfirmation,
      arguments: order,
    );
  }

  Future<void> _handleCheckoutVoiceCommand(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    String transcript,
  ) async {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();

    if (_awaitingVoiceConfirmation) {
      if (lower == 'yes' ||
          lower.contains('yes confirm') ||
          lower.contains('confirm order') ||
          lower == 'confirm' ||
          lower.contains('place order now') ||
          lower == 'proceed') {
        setState(() => _awaitingVoiceConfirmation = false);
        await _executeOrderCreation();
        return;
      }
      if (lower == 'no' ||
          lower.contains('cancel') ||
          lower.contains('stop') ||
          lower.contains('edit')) {
        setState(() => _awaitingVoiceConfirmation = false);
        await voice.speak(
          'Order confirmation cancelled. You can update delivery details, switch payment method, or say place order when ready.',
          context: context,
        );
        return;
      }
    }

    final newName = _extractAfterKeyword(trimmed, [
      'set name to',
      'change name to',
      'my name is',
      'recipient name is',
      'recipient is',
      'name is',
      'set name',
    ]);
    if (newName != null) {
      setState(() => _nameController.text = newName);
      await voice.speak(
        'Recipient name updated to $newName.',
        context: context,
      );
      return;
    }

    final newPhone = _extractAfterKeyword(trimmed, [
      'set phone to',
      'set phone number to',
      'change phone to',
      'phone number is',
      'mobile number is',
      'phone is',
      'mobile is',
      'set phone',
    ]);
    if (newPhone != null) {
      final digits = newPhone.replaceAll(RegExp(r'\D'), '');
      if (digits.length < 10) {
        await voice.speak(
          'Please say a valid 10-digit phone number after set phone to.',
          context: context,
        );
        return;
      }
      setState(() => _phoneController.text = newPhone);
      await voice.speak(
        'Phone number updated to $newPhone.',
        context: context,
      );
      return;
    }

    final newAddress = _extractAfterKeyword(trimmed, [
      'set address to',
      'change address to',
      'delivery address is',
      'deliver to',
      'address is',
      'set address',
    ]);
    if (newAddress != null) {
      if (newAddress.length < 10) {
        await voice.speak(
          'Please say a complete delivery address after set address to.',
          context: context,
        );
        return;
      }
      setState(() => _addressController.text = newAddress);
      await voice.speak(
        'Delivery address updated to $newAddress.',
        context: context,
      );
      return;
    }

    if (lower.contains('cash on delivery') ||
        lower == 'cod' ||
        lower.contains('pay cash')) {
      setState(() => _paymentMethod = PaymentMethod.cashOnDelivery);
      await voice.speak(
        'Selected Cash on Delivery. Say place order when ready.',
        context: context,
      );
      return;
    }

    if (lower.contains('online') ||
        lower.contains('simulated') ||
        lower.contains('upi') ||
        lower.contains('card')) {
      setState(() => _paymentMethod = PaymentMethod.simulatedOnlinePayment);
      await voice.speak(
        'Selected Simulated Online Payment. Say place order when ready.',
        context: context,
      );
      return;
    }

    if (lower.contains('place order') ||
        lower.contains('confirm order') ||
        lower.contains('complete order') ||
        lower.contains('order now') ||
        lower.contains('buy now') ||
        lower == 'confirm') {
      if (appState.isCheckingOut) return;
      if (appState.cartItems.isEmpty) {
        await voice.speak('Your cart is empty.', context: context);
        return;
      }
      if (!_formKey.currentState!.validate()) {
        await voice.speak(
          'Please complete recipient name, phone number, and delivery address first. '
          'Say set address to followed by your address.',
          context: context,
        );
        return;
      }
      setState(() => _awaitingVoiceConfirmation = true);
      await voice.speak(
        'Please confirm placing your order for ${appState.cartCount} ${appState.cartCount == 1 ? 'item' : 'items'}, '
        'total ${Formatters.inr(appState.cartTotal)}, using ${_paymentMethod.displayName}, '
        'delivering to ${_addressController.text.trim()}. Say yes confirm order, or say cancel.',
        context: context,
      );
      return;
    }

    final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
      context,
      appState,
      voice,
      trimmed,
      screenSummary: _buildSpokenSummary(appState),
      helpText:
          'On Checkout you can say: Set name to, Set phone to, Set address to, Cash on delivery, Online payment, Read summary, or Place order.',
    );
    if (handledNav || !context.mounted) return;

    await voice.speak(
      'On Checkout say: Read summary, Cash on delivery, Online payment, Set address to, or Place order.',
      context: context,
    );
  }

  Future<void> _placeOrder() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    if (appState.isCheckingOut) return;

    if (appState.cartItems.isEmpty) {
      voice.speak('Your cart is empty.', context: context);
      return;
    }

    if (!_formKey.currentState!.validate()) {
      const errorMsg = 'Please complete all required delivery details.';
      if (appState.isBlindMode) {
        voice.speak(errorMsg, context: context);
      } else {
        voice.announceForTalkBack(context, errorMsg);
      }
      return;
    }

    if (appState.isAuthenticated && appState.isBlindMode) {
      final prompt =
          'Please confirm placing your order for ${appState.cartCount} ${appState.cartCount == 1 ? 'item' : 'items'} totaling ${Formatters.inr(appState.cartTotal)} using ${_paymentMethod.displayName}.';
      voice.speak(prompt, context: context);
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: const Text('Confirm Order'),
          content: Text(prompt),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: const Text('Confirm Order'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await _executeOrderCreation();
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: _buildSpokenSummary(appState),
              onTranscript: (text) =>
                  _handleCheckoutVoiceCommand(context, appState, voice, text),
            )
          : null,
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              if (!appState.isAuthenticated) ...[
                const DemoDataBanner(
                  message:
                      'Guest Checkout: Sign in to save orders to your account. No real money is charged.',
                ),
                const SizedBox(height: 14),
              ] else if (_paymentMethod == PaymentMethod.simulatedOnlinePayment) ...[
                const DemoDataBanner(
                  message:
                      'Simulated Online Payment: Creates a real order record using simulated payment confirmation (no real money charged).',
                ),
                const SizedBox(height: 14),
              ],
              if (appState.checkoutError != null) ...[
                Card(
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      appState.checkoutError!,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Card(
                color: scheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Order Summary', style: textTheme.titleLarge),
                      ),
                      const SizedBox(height: 10),
                      ...appState.cartItems.map(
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
                      const Divider(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text('Total Payable', style: textTheme.titleMedium),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            Formatters.inr(appState.cartTotal),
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
              const SizedBox(height: 12),
              AccessibleButton(
                label: 'Read Order Summary Aloud',
                icon: Icons.volume_up_rounded,
                isPrimary: false,
                onPressed: () => voice.speak(
                  _buildSpokenSummary(appState),
                  context: context,
                ),
              ),
              const SizedBox(height: 20),
              Semantics(
                header: true,
                child: Text('Delivery Details', style: textTheme.titleLarge),
              ),
              const SizedBox(height: 12),
              AccessibleTextField(
                controller: _nameController,
                label: 'Recipient Name',
                prefixIcon: Icons.person_outline_rounded,
                validator: (v) =>
                    (v == null || v.trim().length < 2) ? 'Enter recipient name' : null,
              ),
              const SizedBox(height: 14),
              AccessibleTextField(
                controller: _phoneController,
                label: 'Phone Number',
                keyboardType: TextInputType.phone,
                prefixIcon: Icons.phone_outlined,
                validator: (v) {
                  final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                  return digits.length < 10 ? 'Enter a valid phone number' : null;
                },
              ),
              const SizedBox(height: 14),
              AccessibleTextField(
                controller: _addressController,
                label: 'Delivery Address',
                prefixIcon: Icons.location_on_outlined,
                maxLines: 2,
                validator: (v) => (v == null || v.trim().length < 10)
                    ? 'Enter a complete delivery address'
                    : null,
              ),
              const SizedBox(height: 20),
              Semantics(
                header: true,
                child: Text('Payment Method', style: textTheme.titleLarge),
              ),
              const SizedBox(height: 10),
              RadioGroup<PaymentMethod>(
                groupValue: _paymentMethod,
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _paymentMethod = value);
                  final appState = AppStateScope.of(context);
                  final msg = 'Selected ${value.displayName}';
                  if (appState.isBlindMode) {
                    voice.speak(msg, context: context);
                  } else {
                    voice.announceForTalkBack(context, msg);
                  }
                },
                child: Column(
                  children: PaymentMethod.values.map((method) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: RadioListTile<PaymentMethod>(
                          value: method,
                          title: Text(
                            method.displayName,
                            style: textTheme.titleMedium,
                          ),
                          subtitle: Text(method.subtitle),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 18),
              if (_awaitingVoiceConfirmation) ...[
                Card(
                  color: scheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Awaiting Final Order Confirmation',
                          style: textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Say "Yes confirm order" or tap Confirm Order below (${Formatters.inr(appState.cartTotal)} via ${_paymentMethod.displayName}).',
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => setState(
                                  () => _awaitingVoiceConfirmation = false,
                                ),
                                child: const Text('Cancel'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: appState.isCheckingOut
                                    ? null
                                    : () {
                                        setState(() =>
                                            _awaitingVoiceConfirmation = false);
                                        _executeOrderCreation();
                                      },
                                child: const Text('Confirm Order'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              AccessibleButton(
                label: appState.isAuthenticated
                    ? (appState.isCheckingOut
                        ? 'Placing Order...'
                        : 'Place Order (${Formatters.inr(appState.cartTotal)})')
                    : 'Place Demo Order (${Formatters.inr(appState.cartTotal)})',
                icon: Icons.check_circle_rounded,
                onPressed: appState.isCheckingOut ? null : _placeOrder,
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }
}
