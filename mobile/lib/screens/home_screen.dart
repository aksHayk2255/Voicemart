import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../data/demo_catalog.dart';
import '../models/product.dart';
import '../widgets/accessible_button.dart';
import '../widgets/cart_badge_button.dart';
import '../widgets/demo_banner.dart';
import '../widgets/ecommerce_grid_card.dart';
import '../widgets/floating_ecommerce_nav.dart';
import '../widgets/input_mode_toggle.dart';
import '../widgets/mode_badge.dart';
import '../widgets/voice_command_bar.dart';

/// Adaptive Home Screen supporting both Regular Shopping Mode and Blind Accessibility Mode.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _manualItemsController = TextEditingController();
  final TextEditingController _manualBudgetController = TextEditingController();
  bool _announced = false;
  bool _catalogRequested = false;

  @override
  void dispose() {
    _searchController.dispose();
    _manualItemsController.dispose();
    _manualBudgetController.dispose();
    super.dispose();
  }

  Future<void> _activateManualMode() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    voice.setHandsFreeEnabled(false);
    await voice.stopListening();
    await appState.setHandsFreeVoiceControl(false, switchToBlindMode: false);
    if (!mounted) return;
    voice.resetToIdle();
  }

  Future<void> _activateFullVoiceMode() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    voice.setVoiceOutputEnabled(true);
    voice.setHandsFreeEnabled(true);
    await appState.setHandsFreeVoiceControl(true, switchToBlindMode: true);
    if (!mounted) return;
    await voice.speak(
      'Full Voice Control enabled. Opening Voice Assistant. Speak your shopping command after the response.',
      context: context,
    );
    if (!mounted) return;
    Navigator.pushNamed(context, AppConstants.routeVoiceAssistant);
  }

  Future<void> _submitManualRequest() async {
    final items = _manualItemsController.text.trim();
    final budgetRaw =
        _manualBudgetController.text.replaceAll(RegExp(r'[^0-9.]'), '').trim();
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter what items you want to buy.'),
        ),
      );
      return;
    }
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final prompt = budgetRaw.isNotEmpty
        ? 'I need $items under ₹$budgetRaw.'
        : 'Find $items';
    voice.setHandsFreeEnabled(false);
    await appState.setHandsFreeVoiceControl(false);
    final parsed = await appState.submitAssistantMessage(prompt);
    if (!mounted) return;
    _manualItemsController.clear();
    _manualBudgetController.clear();
    if (appState.voiceOutputEnabled && appState.isBlindMode) {
      await voice.speak(parsed.spokenReply, context: context);
    }
    if (!mounted) return;
    Navigator.pushNamed(context, AppConstants.routeVoiceAssistant);
  }

  String _welcomeAnnouncement(AppState appState) {
    final name = appState.userName ?? 'Shopper';
    return 'Welcome to VoiceMart AI, $name. Blind Accessibility Mode is active. '
        'Tap Start Voice Shopping to speak what you need, review your recent shopping sessions, '
        'or tap Help for voice guidance.';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    if (!_catalogRequested) {
      _catalogRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          appState.loadHomeCatalog();
          appState.loadPersonalizedRecommendations(silent: true);
        }
      });
    }
    if (!_announced) {
      _announced = true;
      if (appState.isBlindMode && appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            voice.announceScreenTransition(
              context,
              _welcomeAnnouncement(appState),
              autoSpeakScreens: appState.autoSpeakScreens,
            );
          }
        });
      }
    }
  }

  Future<void> _handleVoiceTranscript(String transcript) async {
    final cleaned = transcript.trim();
    if (cleaned.isEmpty) return;
    final lower = cleaned.toLowerCase();
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    if (lower.contains('manual mode') ||
        lower.contains('switch to manual') ||
        lower.contains('exit voice') ||
        lower == 'stop listening') {
      await _activateManualMode();
      if (mounted) {
        voice.speak('Switched to Manual Input mode.', context: context);
      }
      return;
    }

    if (appState.isBlindMode || appState.handsFreeVoiceControl) {
      final handled = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
        context,
        appState,
        voice,
        cleaned,
        screenSummary: _welcomeAnnouncement(appState),
        helpText:
            'Say what you need with a budget, open cart, open orders, open shopping plan, or say switch to manual mode.',
      );
      if (handled) return;
    }

    final parsed = await appState.submitAssistantMessage(cleaned);
    if (!mounted) return;
    voice.speak(parsed.spokenReply, context: context);

    if (parsed.suggestedRoute != null && mounted) {
      Navigator.pushNamed(
        context,
        parsed.suggestedRoute!,
        arguments: parsed.suggestedRoute == AppConstants.routeSearch &&
                parsed.searchParams == null
            ? (parsed.searchQuery ?? cleaned)
            : null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final announcement = _welcomeAnnouncement(appState);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const Color emerald = Color(0xFF0D7A5F);
    const Color emeraldLight = Color(0xFFE6F4EF);
    const Color navy = Color(0xFF0F243E);
    final Color headerBg = isDark ? scheme.surface : Colors.white;
    final Color headerFg = isDark ? scheme.onSurface : navy;

    return Scaffold(
      backgroundColor: isDark ? scheme.surface : const Color(0xFFF7FAF9),
      appBar: AppBar(
        backgroundColor: headerBg,
        foregroundColor: headerFg,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        title: Row(
          children: [
            Icon(
              Icons.mic_rounded,
              size: 22,
              color: isDark ? scheme.primary : emerald,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                AppConstants.appName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: headerFg,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (!appState.isBlindMode)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: () => Navigator.pushNamed(
                  context,
                  AppConstants.routeVoiceAssistant,
                ),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isDark ? scheme.primaryContainer : emeraldLight,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? scheme.primary.withValues(alpha: 0.6)
                          : emerald.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome,
                        size: 14,
                        color: isDark ? scheme.onPrimaryContainer : emerald,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Voice AI',
                        style: TextStyle(
                          color: isDark ? scheme.onPrimaryContainer : emerald,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          IconTheme(
            data: IconThemeData(color: headerFg),
            child: const CartBadgeButton(),
          ),
          Semantics(
            button: true,
            label: 'Settings',
            hint: 'Double tap to open accessibility, voice, and theme settings',
            excludeSemantics: true,
            child: IconButton(
              tooltip: 'Settings',
              icon: Icon(Icons.settings_outlined, color: headerFg),
              onPressed: () =>
                  Navigator.pushNamed(context, AppConstants.routeSettings),
            ),
          ),
        ],
      ),
      body: SafeArea(
        bottom: appState.isBlindMode,
        child: appState.isBlindMode
            ? _BlindAccessibilityHome(
                appState: appState,
                voice: voice,
                announcement: announcement,
                onSelectManual: _activateManualMode,
                onSelectFullVoice: _activateFullVoiceMode,
              )
            : _RegularShoppingHome(
                appState: appState,
                searchController: _searchController,
                manualItemsController: _manualItemsController,
                manualBudgetController: _manualBudgetController,
                onSubmitManualRequest: _submitManualRequest,
                onSelectManual: _activateManualMode,
                onSelectFullVoice: _activateFullVoiceMode,
              ),
      ),
      bottomNavigationBar: appState.isBlindMode
          ? VoiceCommandBar(
              summaryText: announcement,
              onTranscript: _handleVoiceTranscript,
            )
          : FloatingEcommerceNav(
              cartCount: appState.cartCount,
              onHomeTap: () {},
              onPlanTap: () => Navigator.pushNamed(
                context,
                AppConstants.routeShoppingPlan,
              ),
              onExploreTap: () => Navigator.pushNamed(
                context,
                AppConstants.routeSearch,
              ),
              onAccountTap: () => Navigator.pushNamed(
                context,
                AppConstants.routeSettings,
              ),
              onCartTap: () => Navigator.pushNamed(
                context,
                AppConstants.routeCart,
              ),
              onVoiceAssistantTap: () => Navigator.pushNamed(
                context,
                AppConstants.routeVoiceAssistant,
              ),
            ),
    );
  }
}

class _BlindAccessibilityHome extends StatelessWidget {
  const _BlindAccessibilityHome({
    required this.appState,
    required this.voice,
    required this.announcement,
    required this.onSelectManual,
    required this.onSelectFullVoice,
  });

  final AppState appState;
  final VoiceService voice;
  final String announcement;
  final VoidCallback onSelectManual;
  final VoidCallback onSelectFullVoice;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final greetingName =
        appState.userName ?? appState.userEmail ?? 'Shopper';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InputModeToggle(
            fullVoiceActive: true,
            onSelectManual: onSelectManual,
            onSelectFullVoice: onSelectFullVoice,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Welcome, $greetingName',
                  style: textTheme.headlineMedium,
                ),
              ),
              const ModeBadge(),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              'Voice-first mode is active. Use the large controls below or the Speak Command bar at the bottom.',
              style: textTheme.bodyLarge,
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            button: true,
            label: 'Start Voice Shopping',
            hint: 'Opens the dedicated voice assistant screen',
            excludeSemantics: true,
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 72),
                textStyle: textTheme.titleLarge,
              ),
              onPressed: () => Navigator.pushNamed(
                context,
                AppConstants.routeVoiceAssistant,
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.mic_rounded, size: 30),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'Start Voice Shopping',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          AccessibleButton(
            label: 'Review Active Shopping Plan (₹10,000 Demo)',
            icon: Icons.playlist_add_check_rounded,
            isPrimary: false,
            onPressed: () =>
                Navigator.pushNamed(context, AppConstants.routeShoppingPlan),
          ),
          const SizedBox(height: 12),
          AccessibleButton(
            label: 'Repeat Last Response',
            icon: Icons.replay_rounded,
            isPrimary: false,
            onPressed: () => voice.speak(
              appState.lastAssistantResponse,
              context: context,
            ),
          ),
          const SizedBox(height: 12),
          AccessibleButton(
            label: 'Help Command',
            icon: Icons.help_outline_rounded,
            isPrimary: false,
            onPressed: () {
              const helpText =
                  'VoiceMart AI Help: Tap Start Voice Shopping to describe items and budget, '
                  'for example: I need a chair, table and lamp under 10,000 rupees. '
                  'You can also open Shopping Cart, Order History, or Settings.';
              voice.speak(helpText, context: context);
            },
          ),
          const SizedBox(height: 12),
          AccessibleButton(
            label: 'Hear Personalized Recommendations',
            icon: Icons.auto_awesome_rounded,
            semanticHint:
                'Speaks personalized product picks tailored to your shopping preferences and budget',
            isPrimary: false,
            onPressed: () async {
              await appState.loadPersonalizedRecommendations(silent: false);
              if (!context.mounted) return;
              final spoken = appState.personalizedRecommendations.isNotEmpty
                  ? appState.repeatCurrentRecommendationSpoken()
                  : (appState.recommendationExplanationText ??
                      'No personalized recommendations are available yet.');
              await voice.speak(spoken, context: context);
            },
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              'Recent Shopping Sessions',
              style: textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 10),
          ...appState.recentSessions.map(
            (session) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Semantics(
                button: true,
                label: 'Open recent shopping session: $session',
                hint: 'Double tap to review or modify this shopping plan',
                excludeSemantics: true,
                child: Card(
                  color: scheme.surfaceContainerLow,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: Icon(
                      Icons.history_rounded,
                      color: scheme.primary,
                      size: 28,
                    ),
                    title: Text(session, style: textTheme.titleMedium),
                    subtitle: const Text('Tap to inspect or modify plan'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pushNamed(
                      context,
                      AppConstants.routeShoppingPlan,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(16);
              final stackButtons = constraints.maxWidth < 380 || textScale > 22;
              final cartButton = AccessibleButton(
                label: 'Cart (${appState.cartCount})',
                icon: Icons.shopping_cart_outlined,
                semanticHint: 'Opens your shopping cart',
                isPrimary: false,
                onPressed: () =>
                    Navigator.pushNamed(context, AppConstants.routeCart),
              );
              final ordersButton = AccessibleButton(
                label: 'Orders',
                icon: Icons.receipt_long_outlined,
                semanticHint: 'Opens your demonstration order history',
                isPrimary: false,
                onPressed: () => Navigator.pushNamed(
                  context,
                  AppConstants.routeOrderHistory,
                ),
              );
              if (stackButtons) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    cartButton,
                    const SizedBox(height: 12),
                    ordersButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: cartButton),
                  const SizedBox(width: 12),
                  Expanded(child: ordersButton),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          AccessibleButton(
            label: 'Settings & TalkBack Options',
            icon: Icons.settings_outlined,
            isPrimary: false,
            onPressed: () =>
                Navigator.pushNamed(context, AppConstants.routeSettings),
          ),
        ],
      ),
    );
  }
}

class _RegularShoppingHome extends StatelessWidget {
  const _RegularShoppingHome({
    required this.appState,
    required this.searchController,
    required this.manualItemsController,
    required this.manualBudgetController,
    required this.onSubmitManualRequest,
    required this.onSelectManual,
    required this.onSelectFullVoice,
  });

  final AppState appState;
  final TextEditingController searchController;
  final TextEditingController manualItemsController;
  final TextEditingController manualBudgetController;
  final VoidCallback onSubmitManualRequest;
  final VoidCallback onSelectManual;
  final VoidCallback onSelectFullVoice;

  static const Color _emerald = Color(0xFF0D7A5F);
  static const Color _emeraldLight = Color(0xFFE6F4EF);
  static const Color _navy = Color(0xFF0F243E);

  IconData _categoryIcon(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('for you') || lower == 'all') {
      return Icons.auto_awesome_outlined;
    }
    if (lower.contains('furn')) return Icons.chair_outlined;
    if (lower.contains('elec')) return Icons.laptop_mac_rounded;
    if (lower.contains('light')) return Icons.lightbulb_outline_rounded;
    if (lower.contains('appliance') || lower.contains('home')) {
      return Icons.kitchen_outlined;
    }
    return Icons.devices_other_rounded;
  }

  void _openCategory(BuildContext context, String category) {
    if (category == 'For You') {
      appState.searchCatalog(
        query: '',
        category: 'All',
        categoryId: '',
        clearPriceFilters: true,
      );
      Navigator.pushNamed(context, AppConstants.routeSearch);
      return;
    }
    final matchedCat = appState.categories.where(
      (c) => c.name.toLowerCase() == category.toLowerCase(),
    );
    appState.searchCatalog(
      query: '',
      category: category,
      categoryId: matchedCat.isNotEmpty ? matchedCat.first.id : '',
      clearPriceFilters: true,
    );
    Navigator.pushNamed(context, AppConstants.routeSearch);
  }

  Widget _buildProductGrid(
    BuildContext context,
    List<Product> products, {
    Map<String, String> highlightByProductId = const {},
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const double spacing = 10;
        final int cols = constraints.maxWidth >= 700 ? 4 : 3;
        final double cellWidth =
            (constraints.maxWidth - spacing * (cols - 1)) / cols;
        final double textScale =
            MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.4);
        final double mainExtent = cellWidth + (112 * textScale);

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: products.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: spacing,
            mainAxisSpacing: 12,
            mainAxisExtent: mainExtent,
          ),
          itemBuilder: (context, index) {
            final product = products[index];
            return EcommerceGridCard(
              product: product,
              highlightText: highlightByProductId[product.id],
              onTap: () => Navigator.pushNamed(
                context,
                AppConstants.routeProductDetails,
                arguments: product,
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final emeraldColor = isDark ? scheme.primary : _emerald;
    final mintBg = isDark ? scheme.primaryContainer : _emeraldLight;
    final navyColor = isDark ? scheme.primary : _navy;
    final headingColor = isDark ? scheme.onSurface : _navy;

    final greetingName = appState.userName ?? 'Shopper';
    final featured = appState.featuredProducts.isNotEmpty
        ? appState.featuredProducts
        : (appState.usingDemoCatalogFallback
            ? DemoCatalog.featured
            : const <Product>[]);
    final recommended = appState.usingDemoCatalogFallback
        ? DemoCatalog.recommended
        : (featured.length > 3 ? featured.skip(3).toList() : featured);
    final categoryLabels = appState.categories.isNotEmpty
        ? ['For You', ...appState.categories.map((c) => c.name)]
        : ['For You', ...DemoCatalog.categories.where((c) => c != 'All')];

    final hasPersonalized = appState.personalizedRecommendations.isNotEmpty;
    final List<Product> suggestedProducts = hasPersonalized
        ? appState.personalizedRecommendations
            .take(6)
            .map((rec) => rec.product)
            .toList()
        : recommended.take(6).toList();
    final Map<String, String> reasonByProductId = {
      for (final rec in appState.personalizedRecommendations.take(6))
        rec.product.id: rec.matchReason,
    };

    return RefreshIndicator(
      onRefresh: () => appState.loadHomeCatalog(forceRefresh: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InputModeToggle(
              fullVoiceActive: appState.handsFreeVoiceControl,
              onSelectManual: onSelectManual,
              onSelectFullVoice: onSelectFullVoice,
            ),
            const SizedBox(height: 12),
            // Clean Assistant-Style Search Bar & Greeting Header Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? scheme.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                ),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Hello, $greetingName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            color: headingColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 13,
                              color: Color(0xFFB45309),
                            ),
                            SizedBox(width: 4),
                            Text(
                              '₹10k Smart Mode',
                              style: TextStyle(
                                color: Color(0xFFB45309),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: searchController,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (query) {
                            appState.setSearchFilter(
                              query: query,
                              category: 'All',
                            );
                            Navigator.pushNamed(
                              context,
                              AppConstants.routeSearch,
                              arguments: query,
                            );
                          },
                          decoration: InputDecoration(
                            hintText: 'Search products or ask VoiceMart...',
                            hintStyle: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 13.5,
                            ),
                            filled: true,
                            fillColor: isDark
                                ? scheme.surfaceContainerHigh
                                : const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: BorderSide(
                                color: scheme.outlineVariant,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: BorderSide(
                                color: scheme.outlineVariant,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: BorderSide(
                                color: emeraldColor,
                                width: 1.6,
                              ),
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: 'Search Products',
                        excludeSemantics: true,
                        child: Material(
                          color: navyColor,
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: () {
                              final query = searchController.text.trim();
                              appState.setSearchFilter(
                                query: query,
                                category: 'All',
                              );
                              Navigator.pushNamed(
                                context,
                                AppConstants.routeSearch,
                                arguments: query,
                              );
                            },
                            customBorder: const CircleBorder(),
                            child: const Tooltip(
                              message: 'Search',
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: 'Voice Search Assistant',
                        excludeSemantics: true,
                        child: Material(
                          color: emeraldColor,
                          shape: const CircleBorder(),
                          elevation: 2,
                          child: InkWell(
                            onTap: () => Navigator.pushNamed(
                              context,
                              AppConstants.routeVoiceAssistant,
                            ),
                            customBorder: const CircleBorder(),
                            child: Tooltip(
                              message: 'Voice Search Assistant',
                              child: Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.mic_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Manual Shopping Request Card for Regular Users (No Microphone Required)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? scheme.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                ),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.keyboard_alt_outlined,
                        size: 16,
                        color: emeraldColor,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'MANUAL SHOPPING INPUT',
                        style: TextStyle(
                          color: emeraldColor,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: manualItemsController,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Items needed',
                            hintText: 'e.g., chair, table, lamp',
                            isDense: true,
                            filled: true,
                            fillColor: isDark
                                ? scheme.surfaceContainerHigh
                                : const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: scheme.outlineVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: manualBudgetController,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => onSubmitManualRequest(),
                          decoration: InputDecoration(
                            labelText: 'Budget (₹)',
                            hintText: '10000',
                            isDense: true,
                            filled: true,
                            fillColor: isDark
                                ? scheme.surfaceContainerHigh
                                : const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: scheme.outlineVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: navyColor,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onSubmitManualRequest,
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: const Text('Find Plan Manually'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (appState.usingDemoCatalogFallback) ...[
              const DemoDataBanner(),
              const SizedBox(height: 12),
            ],

            // Smart Budget Plan Card matching the AI Recommendation + Combo Summary Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? scheme.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                ),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: emeraldColor,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'SMART BUDGET PLAN',
                            style: TextStyle(
                              color: emeraldColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          '★ 4.6 · Save ₹500',
                          style: TextStyle(
                            color: Color(0xFFB45309),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? scheme.primaryContainer.withValues(alpha: 0.5)
                          : mintBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: emeraldColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '#1 Study Setup: Chair + Table + Lamp',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDark
                                  ? scheme.onPrimaryContainer
                                  : emeraldColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '★ 4.6 · ₹9,500',
                          style: TextStyle(
                            color: isDark
                                ? scheme.onPrimaryContainer
                                : emeraldColor,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: navyColor,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => Navigator.pushNamed(
                            context,
                            AppConstants.routeShoppingPlan,
                          ),
                          child: const Text('Plan Now'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: isDark
                                ? scheme.surface
                                : const Color(0xFFF0FDF9),
                            foregroundColor: emeraldColor,
                            side: BorderSide(
                              color: emeraldColor.withValues(alpha: 0.45),
                            ),
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => Navigator.pushNamed(
                            context,
                            AppConstants.routeProductComparison,
                          ),
                          child: const Text('Compare Items'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Recommended For You Section
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Recommended For You',
                    style: textTheme.titleLarge?.copyWith(
                      color: headingColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'See all recommended products',
                  excludeSemantics: true,
                  child: TextButton(
                    onPressed: () => _openCategory(context, 'For You'),
                    child: Text(
                      'See All',
                      style: TextStyle(
                        color: emeraldColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (suggestedProducts.isNotEmpty)
              _buildProductGrid(
                context,
                suggestedProducts,
                highlightByProductId: reasonByProductId,
              ),
            const SizedBox(height: 18),

            // Categories Pill Strip (keeps accessible Categories header)
            Semantics(
              header: true,
              child: Text(
                'Categories',
                style: textTheme.titleLarge?.copyWith(
                  color: headingColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: categoryLabels.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final category = categoryLabels[index];
                  final selected = index == 0;
                  return Semantics(
                    button: true,
                    label: 'Browse $category',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => _openCategory(context, category),
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? mintBg
                              : (isDark
                                  ? scheme.surfaceContainerLow
                                  : Colors.white),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: selected
                                ? emeraldColor.withValues(alpha: 0.45)
                                : scheme.outlineVariant,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _categoryIcon(category),
                              size: 16,
                              color: selected
                                  ? (isDark
                                      ? scheme.onPrimaryContainer
                                      : emeraldColor)
                                  : headingColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              category,
                              style: TextStyle(
                                color: selected
                                    ? (isDark
                                        ? scheme.onPrimaryContainer
                                        : emeraldColor)
                                    : headingColor,
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),

            // Featured Products Grid
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Featured Products',
                    style: textTheme.titleLarge?.copyWith(
                      color: headingColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _openCategory(context, 'For You'),
                  child: Text(
                    'Explore All',
                    style: TextStyle(
                      color: emeraldColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (appState.isLoadingCatalog && featured.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (featured.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? scheme.surfaceContainerLow : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('No featured products loaded yet.'),
                    ),
                    TextButton(
                      onPressed: () =>
                          appState.loadHomeCatalog(forceRefresh: true),
                      child: Text(
                        'Retry',
                        style: TextStyle(color: emeraldColor),
                      ),
                    ),
                  ],
                ),
              )
            else
              _buildProductGrid(context, featured.take(6).toList()),
          ],
        ),
      ),
    );
  }
}
