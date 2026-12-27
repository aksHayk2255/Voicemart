import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../data/demo_catalog.dart';
import '../widgets/cart_badge_button.dart';
import '../widgets/demo_banner.dart';
import '../widgets/product_card.dart';
import '../widgets/voice_command_bar.dart';

/// Product search and category filtering screen backed by the live catalog API.
class ProductSearchScreen extends StatefulWidget {
  const ProductSearchScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  State<ProductSearchScreen> createState() => _ProductSearchScreenState();
}

class _ProductSearchScreenState extends State<ProductSearchScreen> {
  late final TextEditingController _queryController;
  Timer? _debounce;
  bool _initializedFromArgs = false;
  bool _announced = false;

  String _searchSummarySpeech(AppState appState) {
    final results = appState.catalogProducts;
    if (results.isEmpty) {
      return 'Browse and search screen. No matching products right now. Say search for laptops, reset filters, or go back.';
    }
    final top = results.take(3).toList();
    final topLines = List.generate(
      top.length,
      (i) =>
          'Number ${i + 1}: ${top[i].name} at ${Formatters.inr(top[i].effectivePriceInr)}',
    ).join('. ');
    return 'Showing ${results.length} ${results.length == 1 ? 'product' : 'products'}. '
        '$topLines. '
        'Say add first to cart, open first result, read results, or go to checkout.';
  }

  Future<void> _handleSearchVoiceCommand(
    BuildContext context,
    AppState appState,
    VoiceService voice,
    String transcript,
  ) async {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    final results = appState.catalogProducts;

    final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
      context,
      appState,
      voice,
      trimmed,
      screenSummary: _searchSummarySpeech(appState),
      helpText:
          'On Search you can say: Search for laptops, Show cheaper items, In stock only, Read results, Add first to cart, Open first result, Open cart, or Go to checkout.',
    );
    if (handledNav || !context.mounted) return;

    if (lower.contains('read results') ||
        lower.contains('list products') ||
        lower.contains('read products')) {
      await voice.speak(_searchSummarySpeech(appState), context: context);
      return;
    }

    if (lower.contains('reset filter') || lower.contains('clear filter')) {
      _debounce?.cancel();
      _queryController.clear();
      await appState.searchCatalog(
        query: '',
        category: 'All',
        categoryId: '',
        clearPriceFilters: true,
        sortBy: 'created_at',
        sortOrder: 'desc',
        inStockOnly: false,
      );
      if (context.mounted) {
        await voice.speak(
          'Filters cleared. ${_searchSummarySpeech(appState)}',
          context: context,
        );
      }
      return;
    }

    if (lower.contains('in stock') || lower.contains('available only')) {
      await appState.searchCatalog(inStockOnly: true);
      if (context.mounted) {
        await voice.speak(
          'Filtered to in-stock products. ${_searchSummarySpeech(appState)}',
          context: context,
        );
      }
      return;
    }

    if (lower.contains('sort low') ||
        lower.contains('lowest price') ||
        lower.contains('cheapest')) {
      await appState.searchCatalog(sortBy: 'price', sortOrder: 'asc');
      if (context.mounted) {
        await voice.speak(
          'Sorted by lowest price first. ${_searchSummarySpeech(appState)}',
          context: context,
        );
      }
      return;
    }

    if (lower.contains('sort high') || lower.contains('highest price')) {
      await appState.searchCatalog(sortBy: 'price', sortOrder: 'desc');
      if (context.mounted) {
        await voice.speak(
          'Sorted by highest price first. ${_searchSummarySpeech(appState)}',
          context: context,
        );
      }
      return;
    }

    final bool wantsAdd = RegExp(
      r'\b(add|buy|select)\b',
    ).hasMatch(lower);
    final bool wantsOpenDetails = RegExp(
      r'\b(open|view|details|inspect|describe)\b',
    ).hasMatch(lower);

    if (wantsAdd || wantsOpenDetails) {
      final matched = BlindVoiceNavigator.pickProductFromTranscript(
        lower,
        results,
      );
      if (matched != null) {
        if (wantsAdd && !wantsOpenDetails) {
          if (!matched.isAvailable) {
            await voice.speak(
              '${matched.name} is currently out of stock. Say next or add second.',
              context: context,
            );
            return;
          }
          final ok = await appState.addToCartAsync(matched);
          if (!context.mounted) return;
          final msg = ok
              ? 'Added ${matched.name} for ${Formatters.inr(matched.effectivePriceInr)} to cart. '
                  'Cart total is now ${Formatters.inr(appState.cartTotal)}. '
                  'Say go to checkout, open cart, or keep browsing.'
              : (appState.cartError ?? 'Unable to add ${matched.name} to cart.');
          await voice.speak(msg, context: context);
          return;
        }
        await voice.speak(
          'Opening ${matched.name}.',
          context: context,
        );
        if (context.mounted) {
          Navigator.pushNamed(
            context,
            AppConstants.routeProductDetails,
            arguments: matched,
          );
        }
        return;
      }
    }

    _queryController.text = trimmed;
    final parsed = await appState.executeVoiceCommandAsync(trimmed);
    if (!context.mounted) return;
    _queryController.text = parsed.searchQuery ?? _queryController.text;
    await voice.speak(parsed.spokenReply, context: context);
    if (parsed.suggestedRoute != null &&
        parsed.suggestedRoute != AppConstants.routeSearch &&
        context.mounted) {
      Navigator.pushNamed(context, parsed.suggestedRoute!);
    }
  }

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery ?? '');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedFromArgs) {
      _initializedFromArgs = true;
      final appState = AppStateScope.of(context);
      final voice = VoiceServiceScope.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (appState.categories.isEmpty) {
          await appState.loadHomeCatalog();
          if (!mounted) return;
        }
        if (widget.initialQuery != null) {
          await appState.searchCatalog(
            query: widget.initialQuery,
            category: 'All',
            categoryId: '',
            clearPriceFilters: true,
          );
        } else {
          if (_queryController.text.isEmpty && appState.searchQuery.isNotEmpty) {
            _queryController.text = appState.searchQuery;
          }
          if (appState.catalogProducts.isEmpty && !appState.isLoadingCatalog) {
            await appState.searchCatalog();
          }
        }
        if (!mounted || _announced) return;
        _announced = true;
        if (appState.isBlindMode && appState.autoSpeakScreens) {
          await voice.announceScreenTransition(
            context,
            _searchSummarySpeech(appState),
            autoSpeakScreens: appState.autoSpeakScreens,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  void _onQueryChanged(AppState appState, String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        appState.searchCatalog(query: value);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final categories = appState.categories.isNotEmpty
        ? ['All', ...appState.categories.map((c) => c.name)]
        : [
            'All',
            ...DemoCatalog.categories.where((c) => c != 'All'),
          ];
    final results = appState.catalogProducts;
    final totalCount =
        appState.catalogTotal > 0 ? appState.catalogTotal : results.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Browse & Search'),
        actions: const [CartBadgeButton()],
      ),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: _searchSummarySpeech(appState),
              onTranscript: (text) =>
                  _handleSearchVoiceCommand(context, appState, voice, text),
            )
          : null,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => appState.searchCatalog(page: 1, append: false),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            children: [
              TextField(
                controller: _queryController,
                textInputAction: TextInputAction.search,
                onChanged: (value) => _onQueryChanged(appState, value),
                onSubmitted: (value) {
                  _debounce?.cancel();
                  appState.searchCatalog(query: value);
                },
                decoration: InputDecoration(
                  labelText: 'Search products',
                  hintText: 'Search laptop, chair, lamp, table...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_queryController.text.isNotEmpty)
                        IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _debounce?.cancel();
                            _queryController.clear();
                            appState.searchCatalog(query: '');
                          },
                        ),
                      IconButton(
                        tooltip: 'Voice search',
                        icon: const Icon(Icons.mic_rounded),
                        onPressed: () => voice.startListening(
                          context: context,
                          onTranscript: (text) {
                            _queryController.text = text;
                          },
                          onFinalTranscript: (finalText) async {
                            _queryController.text = finalText;
                            final parsed =
                                await appState.executeVoiceCommandAsync(
                              finalText,
                            );
                            if (context.mounted) {
                              await voice.speak(
                                parsed.spokenReply,
                                context: context,
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: categories.map((category) {
                    final selected = appState.selectedCategory == category;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        selected: selected,
                        label: Text(category),
                        onSelected: (_) {
                          final matched = appState.categories.where(
                            (c) =>
                                c.name.toLowerCase() == category.toLowerCase(),
                          );
                          appState.searchCatalog(
                            category: category,
                            categoryId:
                                matched.isNotEmpty ? matched.first.id : '',
                          );
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 2),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Default Order'),
                        selected: appState.searchSortBy == 'created_at',
                        onSelected: (_) => appState.searchCatalog(
                          sortBy: 'created_at',
                          sortOrder: 'desc',
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Price: Low to High'),
                        selected: appState.searchSortBy == 'price' &&
                            appState.searchSortOrder == 'asc',
                        onSelected: (_) => appState.searchCatalog(
                          sortBy: 'price',
                          sortOrder: 'asc',
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Price: High to Low'),
                        selected: appState.searchSortBy == 'price' &&
                            appState.searchSortOrder == 'desc',
                        onSelected: (_) => appState.searchCatalog(
                          sortBy: 'price',
                          sortOrder: 'desc',
                        ),
                      ),
                    ),
                    FilterChip(
                      label: const Text('In Stock Only'),
                      selected: appState.inStockOnly,
                      onSelected: (value) =>
                          appState.searchCatalog(inStockOnly: value),
                    ),
                  ],
                ),
              ),
              if (appState.usingDemoCatalogFallback) ...[
                const SizedBox(height: 4),
                const DemoDataBanner(),
              ],
              const SizedBox(height: 4),
              Semantics(
                liveRegion: true,
                child: Text(
                  appState.isLoadingCatalog
                      ? 'Searching products...'
                      : 'Showing ${results.length} of $totalCount ${appState.usingDemoCatalogFallback ? 'demonstration ' : ''}${totalCount == 1 ? 'product' : 'products'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 4),
              if (appState.isLoadingCatalog)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (results.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(Icons.search_off_rounded, size: 42),
                        const SizedBox(height: 10),
                        Text(
                          appState.catalogError ??
                              'No matching products found.',
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () {
                            _debounce?.cancel();
                            _queryController.clear();
                            appState.searchCatalog(
                              query: '',
                              category: 'All',
                              categoryId: '',
                              clearPriceFilters: true,
                              sortBy: 'created_at',
                              sortOrder: 'desc',
                              inStockOnly: false,
                            );
                          },
                          child: const Text('Reset Filters'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                ...results.map(
                  (product) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ProductCard(
                      product: product,
                      selectLabel: 'Select',
                      onViewDetails: () => Navigator.pushNamed(
                        context,
                        AppConstants.routeProductDetails,
                        arguments: product,
                      ),
                      onSelectProduct: () {
                        appState.addToCart(product);
                        final msg = '${product.name} added to cart.';
                        if (appState.isBlindMode) {
                          voice.speak(msg, context: context);
                        } else {
                          voice.announceForTalkBack(context, msg);
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(msg)),
                        );
                      },
                    ),
                  ),
                ),
                if (appState.hasMoreProducts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: appState.isLoadingMoreCatalog
                        ? const Center(child: CircularProgressIndicator())
                        : OutlinedButton.icon(
                            onPressed: () => appState.searchCatalog(
                              page: appState.catalogPage + 1,
                              append: true,
                            ),
                            icon: const Icon(Icons.expand_more_rounded),
                            label: Text(
                              'Load More (${results.length} of $totalCount)',
                            ),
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
