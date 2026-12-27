import 'package:material_ui/material_ui.dart';

import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/catalog_intelligence_models.dart';
import '../widgets/accessible_button.dart';
import '../widgets/cart_badge_button.dart';

/// Side-by-side product comparison screen grounded in live PostgreSQL catalog intelligence.
class ProductComparisonScreen extends StatefulWidget {
  const ProductComparisonScreen({super.key, this.budget});

  final double? budget;

  @override
  State<ProductComparisonScreen> createState() =>
      _ProductComparisonScreenState();
}

class _ProductComparisonScreenState extends State<ProductComparisonScreen> {
  bool _loaded = false;
  bool _announced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    if (!_loaded) {
      _loaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await appState.runProductComparison(budget: widget.budget);
        if (!mounted || _announced) return;
        _announced = true;
        if (appState.isBlindMode && appState.autoSpeakScreens) {
          voice.announceScreenTransition(
            context,
            appState.spokenComparisonSummary(),
            autoSpeakScreens: appState.autoSpeakScreens,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final matrix = appState.comparisonMatrix;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Product Comparison'),
        actions: [
          if (appState.comparisonBasket.isNotEmpty)
            IconButton(
              tooltip: 'Clear comparison list',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () {
                appState.clearComparisonBasket();
                voice.announceForTalkBack(context, 'Comparison list cleared.');
              },
            ),
          const CartBadgeButton(),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (appState.isLoadingComparison)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (appState.comparisonError != null)
                Card(
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      appState.comparisonError!,
                      style: textTheme.bodyLarge?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                )
              else if (matrix == null || matrix.entries.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Select at least two products from product details to compare specifications, prices, freshness, and availability.',
                      style: textTheme.bodyLarge,
                    ),
                  ),
                )
              else ...[
                Semantics(
                  container: true,
                  label: matrix.summary,
                  child: Card(
                    color: scheme.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Comparison Summary',
                            style: textTheme.titleMedium?.copyWith(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            matrix.summary,
                            style: textTheme.bodyLarge?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                AccessibleButton(
                  label: 'Read Comparison Aloud',
                  icon: Icons.volume_up_rounded,
                  isPrimary: false,
                  onPressed: () => voice.speak(
                    appState.spokenComparisonSummary(),
                    context: context,
                  ),
                ),
                const SizedBox(height: 18),
                ...matrix.entries.map(
                  (entry) => _CompareEntryCard(
                    entry: entry,
                    isBestValue: entry.productId == matrix.bestValueProductId,
                    specKeys: matrix.specKeys,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CompareEntryCard extends StatelessWidget {
  const _CompareEntryCard({
    required this.entry,
    required this.isBestValue,
    required this.specKeys,
  });

  final ProductCompareEntryModel entry;
  final bool isBestValue;
  final List<String> specKeys;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final inStock = entry.stockQuantity > 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.name,
                    style: textTheme.titleLarge,
                  ),
                ),
                if (isBestValue)
                  Chip(
                    label: const Text('Best Value'),
                    backgroundColor: scheme.secondaryContainer,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${entry.brand ?? 'Unbranded'} • ${entry.category ?? 'General'}',
              style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  label: Text(Formatters.inr(entry.effectivePrice.round())),
                ),
                Chip(
                  label: Text(
                    inStock ? 'In Stock (${entry.stockQuantity})' : 'Out of Stock',
                  ),
                  backgroundColor: inStock
                      ? scheme.secondaryContainer
                      : scheme.errorContainer,
                ),
                Chip(
                  label: Text('Price: ${entry.freshness.status}'),
                  backgroundColor: entry.freshness.isFresh
                      ? scheme.tertiaryContainer
                      : scheme.surfaceContainerHighest,
                ),
                if (entry.budgetFit != null)
                  Chip(
                    label: Text(
                      entry.budgetFit == 'within_budget'
                          ? 'Within Budget'
                          : 'Over Budget',
                    ),
                  ),
              ],
            ),
            if (entry.discountSavings > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Discount savings: ${Formatters.inr(entry.discountSavings.round())}',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (specKeys.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              ...specKeys.map((key) {
                final val = entry.specifications[key];
                final isMissing = val == null || val.trim().isEmpty;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(key, style: textTheme.labelLarge),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          isMissing ? 'Missing in catalog' : val,
                          textAlign: TextAlign.end,
                          style: textTheme.bodyMedium?.copyWith(
                            color: isMissing ? scheme.error : null,
                            fontStyle: isMissing ? FontStyle.italic : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
            if (entry.knownLimitations.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Limitations: ${entry.knownLimitations.join('; ')}',
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
