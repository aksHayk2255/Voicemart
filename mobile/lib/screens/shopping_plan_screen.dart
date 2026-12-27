import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../data/demo_catalog.dart';
import '../models/product.dart';
import '../models/shopping_plan.dart';
import '../widgets/accessible_button.dart';
import '../widgets/cart_badge_button.dart';
import '../widgets/demo_banner.dart';
import '../widgets/product_visual.dart';
import '../widgets/voice_command_bar.dart';

/// Budget-aware multi-product Shopping Plan screen.
class ShoppingPlanScreen extends StatefulWidget {
  const ShoppingPlanScreen({super.key});

  @override
  State<ShoppingPlanScreen> createState() => _ShoppingPlanScreenState();
}

class _ShoppingPlanScreenState extends State<ShoppingPlanScreen> {
  bool _announced = false;

  String _planSummarySpeech(ShoppingPlan plan) {
    if (plan.items.isEmpty) {
      return 'Your shopping plan is currently empty. Tap Restore Demo Plan to reload the 10,000 rupee study bundle.';
    }
    final itemsText = plan.items
        .map((i) => '${i.slotLabel}: ${i.product.name} at ${Formatters.inr(i.product.priceInr)}')
        .join('. ');
    return 'Shopping plan for ${plan.prompt}. '
        '$itemsText. '
        'Total is ${Formatters.inr(plan.totalCost)}. '
        'Remaining budget is ${Formatters.inr(plan.remainingBudget)}. '
        'Say confirm plan, proceed to checkout, remove an item, or repeat.';
  }

  Future<void> _handlePlanVoiceCommand(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    String transcript,
  ) async {
    final lower = transcript.toLowerCase().trim();
    if (lower.isEmpty) return;

    if (lower.contains('confirm plan') ||
        lower.contains('confirm shopping') ||
        lower.contains('approve plan') ||
        lower.contains('add all to cart')) {
      final plan = appState.activePlan;
      if (plan.items.isEmpty) {
        await voice.speak(
          'Your shopping plan is empty. Say restore demo plan or start a new search.',
          context: context,
        );
        return;
      }
      appState.confirmPlanToCart();
      await voice.speak(
        'Shopping plan confirmed. ${plan.items.length} items added to cart for ${Formatters.inr(plan.totalCost)}. Opening cart.',
        context: context,
      );
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeCart);
      }
      return;
    }

    if (lower.contains('proceed to checkout') ||
        lower.contains('go to checkout') ||
        lower == 'checkout') {
      if (appState.cartItems.isEmpty && appState.activePlan.items.isNotEmpty) {
        appState.confirmPlanToCart();
      }
      if (appState.cartItems.isEmpty) {
        await voice.speak(
          'Your shopping plan and cart are empty. Start a search first.',
          context: context,
        );
        return;
      }
      await voice.speak(
        'Shopping plan confirmed. Proceeding to checkout for ${Formatters.inr(appState.cartTotal)}.',
        context: context,
      );
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeCheckout);
      }
      return;
    }

    if (lower.contains('restore') && lower.contains('plan')) {
      appState.resetDefaultPlan();
      await voice.speak(
        _planSummarySpeech(appState.activePlan),
        context: context,
      );
      return;
    }

    final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
      context,
      appState,
      voice,
      transcript,
      screenSummary: _planSummarySpeech(appState.activePlan),
      helpText:
          'On Shopping Plan you can say: Confirm plan, Proceed to checkout, Remove lamp, Change chair budget, Restore plan, or Repeat.',
    );
    if (handledNav || !context.mounted) return;

    final parsed = await appState.executeVoiceCommandAsync(transcript);
    if (!context.mounted) return;
    await voice.speak(parsed.spokenReply, context: context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_announced) {
      _announced = true;
      final appState = AppStateScope.of(context);
      final voice = VoiceServiceScope.of(context);
      if (appState.isBlindMode && appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            voice.announceScreenTransition(
              context,
              _planSummarySpeech(appState.activePlan),
              autoSpeakScreens: appState.autoSpeakScreens,
            );
          }
        });
      }
    }
  }

  Future<void> _showReplaceSheet(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    int itemIndex,
    ShoppingPlanItem currentItem,
  ) async {
    final candidates = DemoCatalog.byCategory(currentItem.product.category)
        .where((p) => p.id != currentItem.product.id)
        .toList();
    final options = candidates.isNotEmpty
        ? candidates
        : DemoCatalog.products
            .where((p) => p.id != currentItem.product.id)
            .take(5)
            .toList();

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Replace ${currentItem.slotLabel}',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: options.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final Product alt = options[idx];
                      return Semantics(
                        button: true,
                        label:
                            'Select ${alt.name} for ${Formatters.inr(alt.priceInr)}',
                        child: Card(
                          child: ListTile(
                            title: Text(alt.name),
                            subtitle: Text(
                              '${Formatters.inr(alt.effectivePriceInr)}${alt.rating != null ? ' • Rated ${alt.rating!.toStringAsFixed(1)}' : ''}',
                            ),
                            trailing: const Icon(Icons.swap_horiz_rounded),
                            onTap: () {
                              appState.replacePlanItem(itemIndex, alt);
                              Navigator.pop(sheetContext);
                              voice.speak(
                                'Replaced ${currentItem.slotLabel} with ${alt.name} at ${Formatters.inr(alt.priceInr)}.',
                                context: context,
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final plan = appState.activePlan;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shopping Plan'),
        actions: const [CartBadgeButton()],
      ),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: _planSummarySpeech(plan),
              onTranscript: (text) =>
                  _handlePlanVoiceCommand(context, appState, voice, text),
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            const DemoDataBanner(
              message:
                  'Sample Shopping Plan: Explore budget tracking, item swaps, and voice readout.',
            ),
            const SizedBox(height: 14),
            Semantics(
              container: true,
              label:
                  'Request: ${plan.prompt}. Total ${Formatters.inr(plan.totalCost)}. Remaining budget ${Formatters.inr(plan.remainingBudget)}.',
              child: Card(
                color: plan.isWithinBudget
                    ? scheme.primaryContainer.withValues(alpha: 0.5)
                    : scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your Request', style: textTheme.labelLarge),
                      const SizedBox(height: 4),
                      Text(
                        '"${plan.prompt}"',
                        style: textTheme.titleMedium,
                      ),
                      const Divider(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(child: Text('Total:', style: textTheme.titleMedium)),
                          const SizedBox(width: 8),
                          Text(
                            Formatters.inr(plan.totalCost),
                            style: textTheme.headlineMedium?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text('Remaining budget:', style: textTheme.bodyLarge),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            Formatters.inr(plan.remainingBudget),
                            style: textTheme.titleMedium?.copyWith(
                              color: plan.isWithinBudget
                                  ? Colors.green.shade700
                                  : scheme.error,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            AccessibleButton(
              label: 'Repeat Shopping Plan',
              icon: Icons.volume_up_rounded,
              isPrimary: false,
              onPressed: () =>
                  voice.speak(_planSummarySpeech(plan), context: context),
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text('Planned Products', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 10),
            if (plan.items.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Text(
                        'All items were removed from this plan.',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      AccessibleButton(
                        label: 'Restore ₹10,000 Demo Plan',
                        icon: Icons.restore_rounded,
                        isPrimary: false,
                        onPressed: () => appState.resetDefaultPlan(),
                      ),
                    ],
                  ),
                ),
              )
            else
              ...List.generate(plan.items.length, (index) {
                final item = plan.items[index];
                final priceStr = Formatters.inr(item.product.priceInr);
                return Padding(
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
                                '${item.slotLabel}: ${item.product.name}, $priceStr. ${item.product.description}',
                            excludeSemantics: true,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ProductVisual(
                                  product: item.product,
                                  width: 72,
                                  height: 72,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${item.slotLabel}: $priceStr',
                                        style: textTheme.titleMedium?.copyWith(
                                          color: scheme.primary,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.product.name,
                                        style: textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.product.description,
                                        style: textTheme.bodyMedium,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Semantics(
                                button: true,
                                label: 'Replace ${item.slotLabel}',
                                hint:
                                    'Opens alternative ${item.slotLabel.toLowerCase()} products',
                                excludeSemantics: true,
                                child: OutlinedButton.icon(
                                  onPressed: () => _showReplaceSheet(
                                    context,
                                    appState,
                                    voice,
                                    index,
                                    item,
                                  ),
                                  icon: const Icon(Icons.swap_horiz_rounded),
                                  label: const Text('Replace'),
                                ),
                              ),
                              Semantics(
                                button: true,
                                label: 'Remove ${item.slotLabel}',
                                hint:
                                    'Removes ${item.product.name} from this plan',
                                excludeSemantics: true,
                                child: OutlinedButton.icon(
                                  onPressed: () {
                                    appState.removePlanItem(index);
                                    final updated = appState.activePlan;
                                    final msg =
                                        'Removed ${item.slotLabel} from shopping plan. New total is ${Formatters.inr(updated.totalCost)}, remaining budget ${Formatters.inr(updated.remainingBudget)}.';
                                    if (appState.isBlindMode) {
                                      voice.speak(msg, context: context);
                                    } else {
                                      voice.announceForTalkBack(context, msg);
                                    }
                                  },
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  label: const Text('Remove'),
                                ),
                              ),
                              Semantics(
                                button: true,
                                label: 'View details for ${item.product.name}',
                                excludeSemantics: true,
                                child: TextButton.icon(
                                  onPressed: () => Navigator.pushNamed(
                                    context,
                                    AppConstants.routeProductDetails,
                                    arguments: item.product,
                                  ),
                                  icon: const Icon(Icons.info_outline_rounded),
                                  label: const Text('View Details'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            const SizedBox(height: 16),
            AccessibleButton(
              label: 'Confirm Shopping Plan',
              icon: Icons.check_circle_outline_rounded,
              onPressed: plan.items.isEmpty
                  ? null
                  : () {
                      appState.confirmPlanToCart();
                      voice.speak(
                        'Shopping plan confirmed. ${plan.items.length} items added to cart. Opening cart.',
                        context: context,
                      );
                      Navigator.pushNamed(context, AppConstants.routeCart);
                    },
            ),
          ],
        ),
        ),
      ),
    );
  }
}
