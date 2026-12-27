import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/product.dart';
import '../widgets/accessible_button.dart';
import '../widgets/cart_badge_button.dart';
import '../widgets/product_card.dart';
import '../widgets/product_visual.dart';
import '../widgets/voice_command_bar.dart';

/// Product Details screen with specifications, features, availability, and read-aloud control.
class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({super.key, required this.product});

  final Product product;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  bool _announced = false;
  bool _fetchedRemote = false;
  bool _loadingDetails = false;
  late Product _product;

  @override
  void initState() {
    super.initState();
    _product = widget.product;
  }

  String _fullSpokenDetails(Product p) {
    final brandText =
        (p.brand != null && p.brand!.trim().isNotEmpty) ? 'Brand: ${p.brand}. ' : '';
    final priceText = p.hasDiscount
        ? 'Discounted price: ${Formatters.inr(p.effectivePriceInr)}, regular price ${Formatters.inr(p.priceInr)}. '
        : 'Price: ${Formatters.inr(p.effectivePriceInr)}. ';
    final ratingText =
        p.rating != null ? 'Rated ${p.rating!.toStringAsFixed(1)} out of 5. ' : '';
    final featuresText =
        p.features.isNotEmpty ? 'Key features: ${p.features.join('. ')}. ' : '';
    final specsText = p.specifications.isNotEmpty
        ? 'Specifications: ${p.specifications.entries.map((e) => '${e.key}: ${e.value}').join('. ')}.'
        : '';
    return '${p.name}. $brandText'
        'Category: ${p.category}. $priceText$ratingText${p.availability}. '
        'Description: ${p.description} $featuresText$specsText';
  }

  Future<void> _handleDetailsVoiceCommand(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    Product product,
    String transcript,
  ) async {
    final lower = transcript.toLowerCase().trim();
    if (lower.isEmpty) return;

    if (lower.contains('buy now') || lower.contains('order now')) {
      if (!product.isAvailable) {
        await voice.speak(
          '${product.name} is currently out of stock and cannot be ordered.',
          context: context,
        );
        return;
      }
      final ok = await appState.addToCartAsync(product);
      if (!context.mounted) return;
      if (!ok) {
        await voice.speak(
          appState.cartError ?? 'Unable to add ${product.name} to cart.',
          context: context,
        );
        return;
      }
      await voice.speak(
        'Added ${product.name} for ${Formatters.inr(product.effectivePriceInr)}. Opening checkout.',
        context: context,
      );
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeCheckout);
      }
      return;
    }

    if (lower.contains('add to cart') ||
        lower.contains('add this') ||
        lower.contains('select product') ||
        lower.contains('add product') ||
        lower == 'add') {
      if (!product.isAvailable) {
        await voice.speak(
          '${product.name} is currently out of stock.',
          context: context,
        );
        return;
      }
      final ok = await appState.addToCartAsync(product);
      if (!context.mounted) return;
      final msg = ok
          ? 'Added ${product.name} for ${Formatters.inr(product.effectivePriceInr)} to cart. '
              'Cart total is ${Formatters.inr(appState.cartTotal)}. '
              'Say go to checkout, open cart, or go back.'
          : (appState.cartError ?? 'Unable to add product to cart.');
      await voice.speak(msg, context: context);
      return;
    }

    if (lower.contains('read detail') ||
        lower.contains('full detail') ||
        lower.contains('specification') ||
        lower.contains('description')) {
      await voice.speak(_fullSpokenDetails(product), context: context);
      return;
    }

    if (lower.contains('explain') || lower.contains('why recommended')) {
      final exp = appState.currentProductExplanation;
      if (exp != null) {
        final missingPart = exp.missingSpecifications.isNotEmpty
            ? ' Unavailable specs: ${exp.missingSpecifications.join(', ')}.'
            : '';
        await voice.speak('${exp.whyRecommended}$missingPart', context: context);
      } else {
        await voice.speak(_fullSpokenDetails(product), context: context);
      }
      return;
    }

    if (lower.contains('compare')) {
      if (!appState.isInComparisonBasket(product.id)) {
        appState.toggleCompareProduct(product);
      }
      await voice.speak(
        'Added ${product.name} to comparison (${appState.comparisonBasket.length} items). Opening comparison.',
        context: context,
      );
      if (context.mounted) {
        Navigator.pushNamed(context, AppConstants.routeProductComparison);
      }
      return;
    }

    final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
      context,
      appState,
      voice,
      transcript,
      screenSummary: _fullSpokenDetails(product),
      helpText:
          'On Product Details you can say: Read details, Add to cart, Buy now, Add to compare, Open cart, Go to checkout, or Go back.',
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    if (!_announced) {
      _announced = true;
      if (appState.isBlindMode && appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            voice.announceScreenTransition(
              context,
              _product.spokenSummary,
              autoSpeakScreens: appState.autoSpeakScreens,
            );
          }
        });
      }
    }
    if (!_fetchedRemote) {
      _fetchedRemote = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (!_product.isDemoData) {
          setState(() => _loadingDetails = true);
          final refreshed = await appState.loadProductDetails(_product);
          if (!mounted) return;
          setState(() {
            _product = refreshed;
            _loadingDetails = false;
          });
        }
        await appState.loadProductInsights(_product);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final priceLabel = Formatters.inr(product.effectivePriceInr);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Product Details'),
        actions: const [CartBadgeButton()],
      ),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: _fullSpokenDetails(product),
              onTranscript: (text) => _handleDetailsVoiceCommand(
                context,
                appState,
                voice,
                product,
                text,
              ),
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            if (_loadingDetails) ...[
              const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: 12),
            ],
            ProductVisual(product: product, height: 230),
            const SizedBox(height: 18),
            if (product.brand != null && product.brand!.trim().isNotEmpty) ...[
              Text(
                product.brand!,
                style: textTheme.labelLarge?.copyWith(color: scheme.primary),
              ),
              const SizedBox(height: 4),
            ],
            Semantics(
              header: true,
              child: Text(product.name, style: textTheme.headlineMedium),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  priceLabel,
                  style: textTheme.headlineMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (product.hasDiscount)
                  Text(
                    Formatters.inr(product.priceInr),
                    style: textTheme.titleMedium?.copyWith(
                      decoration: TextDecoration.lineThrough,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (product.rating != null)
                  Chip(
                    avatar: Icon(Icons.star_rounded, color: Colors.amber.shade700),
                    label: Text('${product.rating!.toStringAsFixed(1)} / 5'),
                  ),
                Chip(
                  label: Text(product.availability),
                  backgroundColor: product.isAvailable
                      ? scheme.secondaryContainer
                      : scheme.errorContainer,
                ),
                if (appState.currentProductIntelligence != null)
                  Chip(
                    avatar: Icon(
                      appState.currentProductIntelligence!.freshness.isFresh
                          ? Icons.verified_outlined
                          : Icons.schedule_outlined,
                      size: 18,
                    ),
                    label: Text(
                      switch (appState.currentProductIntelligence!.freshness.status) {
                        'fresh' => 'Price Fresh',
                        'stale' => 'Price Stale',
                        _ => 'Price Unverified',
                      },
                    ),
                    backgroundColor:
                        appState.currentProductIntelligence!.freshness.isFresh
                            ? scheme.tertiaryContainer
                            : scheme.surfaceContainerHighest,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            AccessibleButton(
              label: 'Read Product Details Aloud',
              icon: Icons.volume_up_rounded,
              isPrimary: false,
              onPressed: () =>
                  voice.speak(_fullSpokenDetails(product), context: context),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: AccessibleButton(
                    label: appState.isInComparisonBasket(product.id)
                        ? 'Added to Compare'
                        : 'Add to Compare',
                    icon: appState.isInComparisonBasket(product.id)
                        ? Icons.check_rounded
                        : Icons.compare_arrows_rounded,
                    isPrimary: false,
                    onPressed: () {
                      final added = appState.toggleCompareProduct(product);
                      final msg = added
                          ? '${product.name} added to comparison list. ${appState.comparisonBasket.length} selected.'
                          : '${product.name} removed from comparison list.';
                      if (appState.isBlindMode) {
                        voice.speak(msg, context: context);
                      } else {
                        voice.announceForTalkBack(context, msg);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(msg)),
                        );
                      }
                    },
                  ),
                ),
                if (appState.comparisonBasket.length >= 2) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: AccessibleButton(
                      label: 'Compare (${appState.comparisonBasket.length})',
                      icon: Icons.view_column_rounded,
                      onPressed: () => Navigator.pushNamed(
                        context,
                        AppConstants.routeProductComparison,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text('Description', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 6),
            Text(product.description, style: textTheme.bodyLarge),
            if (product.features.isNotEmpty) ...[
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text('Key Features', style: textTheme.titleLarge),
              ),
              const SizedBox(height: 8),
              ...product.features.map(
                (feature) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(feature, style: textTheme.bodyLarge)),
                    ],
                  ),
                ),
              ),
            ],
            if (product.specifications.isNotEmpty) ...[
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text('Specifications', style: textTheme.titleLarge),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: product.specifications.entries.map((entry) {
                    return Semantics(
                      container: true,
                      label: '${entry.key}: ${entry.value}',
                      excludeSemantics: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 2,
                              child: Text(entry.key, style: textTheme.labelLarge),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: Text(
                                entry.value,
                                style: textTheme.bodyMedium,
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            if (appState.currentProductIntelligence != null) ...[
              if (appState
                  .currentProductIntelligence!.missingSpecifications.isNotEmpty) ...[
                const SizedBox(height: 12),
                Semantics(
                  container: true,
                  label:
                      'Missing specification notice: ${appState.currentProductIntelligence!.missingSpecifications.join(', ')}',
                  child: Card(
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Missing catalog specs: ${appState.currentProductIntelligence!.missingSpecifications.join(', ')}',
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onErrorContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (appState.currentProductIntelligence!.variants.isNotEmpty) ...[
                const SizedBox(height: 18),
                Semantics(
                  header: true,
                  child: Text('Available Variants', style: textTheme.titleLarge),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: appState.currentProductIntelligence!.variants
                      .map(
                        (v) => Chip(
                          label: Text(
                            '${v.variantName} (${Formatters.inr(v.effectivePrice.round())})',
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  'Price History & Data Freshness',
                  style: textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        appState.currentProductIntelligence!.freshness.notice,
                        style: textTheme.bodyMedium,
                      ),
                      if (appState.currentPriceHistory?.previousPrice != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Previous observed price: ${Formatters.inr(appState.currentPriceHistory!.previousPrice!.round())}',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (appState.currentPriceHistory != null &&
                          appState.currentPriceHistory!.observations.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ...appState.currentPriceHistory!.observations
                            .take(3)
                            .map(
                              (obs) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '${Formatters.inr(obs.price.round())} • ${obs.availabilityStatus} (${obs.source})',
                                  style: textTheme.bodySmall,
                                ),
                              ),
                            ),
                      ],
                      const SizedBox(height: 10),
                      AccessibleButton(
                        label: 'Read Price History Aloud',
                        icon: Icons.timeline_rounded,
                        isPrimary: false,
                        onPressed: () => voice.speak(
                          appState.spokenPriceHistorySummary(),
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  'Verified Review Analytics',
                  style: textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    appState.currentProductIntelligence!.reviewSummary
                            .hasVerifiedReviews
                        ? '${appState.currentProductIntelligence!.reviewSummary.notice} '
                            'Positive themes: ${appState.currentProductIntelligence!.reviewSummary.positiveThemes.join(', ')}.'
                        : appState.currentProductIntelligence!.reviewSummary.notice,
                    style: textTheme.bodyMedium,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (appState.currentProductExplanation != null ||
                appState.isLoadingProductInsights) ...[
              Semantics(
                header: true,
                child: Text(
                  'Why Recommended & Specifications Check',
                  style: textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                color: scheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (appState.isLoadingProductInsights &&
                          appState.currentProductExplanation == null)
                        const LinearProgressIndicator(minHeight: 3)
                      else if (appState.currentProductExplanation != null) ...[
                        Text(
                          appState.currentProductExplanation!.whyRecommended,
                          style: textTheme.bodyLarge,
                        ),
                        if (appState.currentProductExplanation!
                            .missingSpecifications.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Unavailable details: ${appState.currentProductExplanation!.missingSpecifications.join(', ')}',
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (appState.currentProductExplanation!
                            .knownLimitations.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Limitations: ${appState.currentProductExplanation!.knownLimitations.join(' ')}',
                            style: textTheme.bodyMedium,
                          ),
                        ],
                        if (appState
                            .currentProductExplanation!.sources.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: appState
                                .currentProductExplanation!.sources
                                .map(
                                  (src) => Chip(
                                    label: Text(src.source),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 10),
                        AccessibleButton(
                          label: 'Read Explanation Aloud',
                          icon: Icons.record_voice_over_rounded,
                          isPrimary: false,
                          onPressed: () {
                            final exp = appState.currentProductExplanation!;
                            final missingPart =
                                exp.missingSpecifications.isNotEmpty
                                    ? ' Unavailable specs: ${exp.missingSpecifications.join(', ')}.'
                                    : '';
                            voice.speak(
                              '${exp.whyRecommended}$missingPart',
                              context: context,
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
            ],
            if (appState.similarProducts.isNotEmpty) ...[
              Semantics(
                header: true,
                child: Text('Similar Products', style: textTheme.titleLarge),
              ),
              const SizedBox(height: 8),
              ...appState.similarProducts.take(3).map(
                (alt) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ProductCard(
                    product: alt,
                    compact: true,
                    onViewDetails: () => Navigator.pushNamed(
                      context,
                      AppConstants.routeProductDetails,
                      arguments: alt,
                    ),
                    onSelectProduct: () {
                      appState.addToCartAsync(alt);
                      final msg = '${alt.name} added to cart.';
                      if (appState.isBlindMode) {
                        voice.speak(msg, context: context);
                      } else {
                        voice.announceForTalkBack(context, msg);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(msg)),
                        );
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            AccessibleButton(
              label: product.isAvailable
                  ? 'Add to Cart — $priceLabel'
                  : 'Currently Out of Stock',
              icon: Icons.add_shopping_cart_rounded,
              semanticHint: product.isAvailable
                  ? 'Adds ${product.name} to your shopping cart'
                  : '${product.name} is currently unavailable',
              onPressed: product.isAvailable
                  ? () {
                      appState.addToCartAsync(product);
                      final msg = '${product.name} added to cart.';
                      if (appState.isBlindMode) {
                        voice.speak(msg, context: context);
                      } else {
                        voice.announceForTalkBack(context, msg);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(msg)),
                        );
                      }
                    }
                  : null,
            ),
          ],
        ),
        ),
      ),
    );
  }
}
