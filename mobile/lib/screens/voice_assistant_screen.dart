import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/blind_voice_navigator.dart';
import '../core/services/voice_command_parser.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../core/utils/formatters.dart';
import '../models/product.dart';
import '../models/shopping_plan.dart';
import '../widgets/accessible_button.dart';
import '../widgets/demo_banner.dart';
import '../widgets/input_mode_toggle.dart';
import '../widgets/product_visual.dart';

/// Conversational VoiceMart Assistant screen pairing hands-free voice I/O
/// with rich product recommendation cards and budget bundle comparisons.
class VoiceAssistantScreen extends StatefulWidget {
  const VoiceAssistantScreen({super.key});

  @override
  State<VoiceAssistantScreen> createState() => _VoiceAssistantScreenState();
}

class _VoiceAssistantScreenState extends State<VoiceAssistantScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _pulseController;
  VoiceService? _voiceRef;
  String _recognizedSpeech = '';
  bool _announced = false;
  int _lastMessageCount = 0;

  static const Color _emerald = Color(0xFF0D7A5F);
  static const Color _emeraldLight = Color(0xFFE6F4EF);
  static const Color _navy = Color(0xFF0F243E);

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      lowerBound: 0.92,
      upperBound: 1.08,
    );
  }

  @override
  void dispose() {
    if (_voiceRef?.onSpeechCompleted == _handleHandsFreeSpeechCompleted) {
      _voiceRef?.onSpeechCompleted = null;
    }
    _pulseController.dispose();
    _scrollController.dispose();
    _textController.dispose();
    super.dispose();
  }

  void _handleHandsFreeSpeechCompleted() {
    if (!mounted) return;
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    if (!appState.handsFreeVoiceControl || !voice.handsFreeEnabled) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (voice.isListening || voice.isProcessing) return;

    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      if (!appState.handsFreeVoiceControl || !voice.handsFreeEnabled) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (voice.isListening || voice.isProcessing || voice.isSpeaking) return;
      _startListeningNow();
    });
  }

  Future<void> _setInputMode({required bool fullVoice}) async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    if (fullVoice) {
      voice.setVoiceOutputEnabled(true);
      voice.setHandsFreeEnabled(true);
      await appState.setHandsFreeVoiceControl(true);
      if (!mounted) return;
      await voice.speak(
        'Full Voice Control active. Speak your shopping command after this prompt.',
        context: context,
      );
    } else {
      voice.setHandsFreeEnabled(false);
      await voice.stopListening();
      voice.resetToIdle();
      await appState.setHandsFreeVoiceControl(false);
    }
  }

  Future<void> _startListeningNow() async {
    final voice = VoiceServiceScope.of(context);
    if (voice.isListening) return;
    _pulseController.repeat(reverse: true);
    final started = await voice.startListening(
      context: context,
      onTranscript: (text) {
        if (mounted) {
          setState(() => _recognizedSpeech = text);
        }
      },
      onFinalTranscript: (finalText) {
        _pulseController.stop();
        if (mounted && finalText.trim().isNotEmpty) {
          _submitPrompt(finalText, fromVoice: true);
        }
      },
    );
    if (!started && mounted) {
      _pulseController.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    _voiceRef = voice;
    voice.setHandsFreeEnabled(appState.handsFreeVoiceControl);
    voice.onSpeechCompleted = _handleHandsFreeSpeechCompleted;
    if (!_announced) {
      _announced = true;
      if ((appState.isBlindMode || appState.handsFreeVoiceControl) &&
          appState.autoSpeakScreens) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            voice.announceScreenTransition(
              context,
              appState.handsFreeVoiceControl
                  ? 'Full Voice Control ready. Speak your shopping command after this prompt, or say switch to manual mode.'
                  : 'Voice Assistant ready. Tap the microphone button or type a shopping command.',
              autoSpeakScreens: appState.autoSpeakScreens,
            );
          }
        });
      }
    }

    final currentCount = appState.conversationHistory.length;
    if (_lastMessageCount == 0) {
      _lastMessageCount = currentCount;
    } else if (currentCount != _lastMessageCount) {
      final shouldScroll = currentCount > _lastMessageCount;
      _lastMessageCount = currentCount;
      if (shouldScroll && !appState.isBlindMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) {
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
            );
          }
        });
      }
    }
  }

  Future<void> _submitPrompt(
    String rawText, {
    bool fromVoice = false,
  }) async {
    final prompt = rawText.trim();
    if (prompt.isEmpty) return;

    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final lower = prompt.toLowerCase();

    setState(() => _recognizedSpeech = prompt);

    if (lower == 'stop listening' ||
        lower.contains('exit voice mode') ||
        lower.contains('exit voice control') ||
        lower.contains('manual mode') ||
        lower.contains('switch to manual')) {
      _textController.clear();
      await _setInputMode(fullVoice: false);
      if (mounted && fromVoice) {
        await voice.speak(
          'Switched to Manual Input mode. You can type your requests anytime.',
          context: context,
        );
      }
      return;
    }

    if (lower.contains('hands free') ||
        lower.contains('full voice mode') ||
        lower.contains('full voice control') ||
        lower.contains('start voice control')) {
      _textController.clear();
      await _setInputMode(fullVoice: true);
      return;
    }

    if (appState.isBlindMode || appState.handsFreeVoiceControl) {
      final handledNav = await BlindVoiceNavigator.handleCommonNavigationOrSummary(
        context,
        appState,
        voice,
        prompt,
        screenSummary:
            'VoiceMart Assistant screen. ${appState.lastAssistantResponse}',
        helpText:
            'Say what you want to buy with a budget, add first item, open cart, go to checkout, open orders, or say switch to manual mode.',
      );
      if (handledNav) {
        _textController.clear();
        return;
      }
      if (!mounted) return;

      if (lower.contains('confirm shopping plan') ||
          lower.contains('confirm plan') ||
          lower.contains('approve plan')) {
        if (appState.activePlan.items.isNotEmpty) {
          appState.confirmPlanToCart();
          _textController.clear();
          final reply =
              'Shopping plan confirmed. ${appState.cartCount} items added to cart totaling ${Formatters.inr(appState.cartTotal)}. Opening cart.';
          appState.recordVoiceExchange(
            userText: prompt,
            assistantText: reply,
            actionLabel: 'Open Cart',
            actionRoute: AppConstants.routeCart,
          );
          await voice.speak(reply, context: context);
          if (mounted) {
            Navigator.pushNamed(context, AppConstants.routeCart);
          }
          return;
        }
      }

      final bool wantsAdd = RegExp(r'\b(add|select|buy)\b').hasMatch(lower) &&
          !lower.contains('address');
      final bool wantsOpenDetails =
          RegExp(r'\b(open|view|details|inspect)\b').hasMatch(lower) &&
              !lower.contains('cart') &&
              !lower.contains('plan') &&
              !lower.contains('checkout') &&
              !lower.contains('order');

      if (wantsAdd || wantsOpenDetails) {
        final List<Product> candidatePool = [];
        for (final msg in appState.conversationHistory.reversed) {
          if (!msg.isUser && msg.products.isNotEmpty) {
            candidatePool.addAll(msg.products);
            break;
          }
        }
        for (final rec in appState.activeRecommendations) {
          if (!candidatePool.any((p) => p.id == rec.product.id)) {
            candidatePool.add(rec.product);
          }
        }
        if (candidatePool.isNotEmpty) {
          Product? target =
              BlindVoiceNavigator.pickProductFromTranscript(lower, candidatePool);
          if (target == null && lower.contains('recommended')) {
            target = appState.currentRecommendation?.product ?? candidatePool.first;
          }
          if (target != null) {
            _textController.clear();
            if (wantsAdd && !wantsOpenDetails) {
              if (!target.isAvailable) {
                await voice.speak(
                  '${target.name} is currently out of stock.',
                  context: context,
                );
                return;
              }
              final ok = await appState.addToCartAsync(target);
              if (!mounted) return;
              final reply = ok
                  ? 'Added ${target.name} for ${Formatters.inr(target.effectivePriceInr)} to cart. '
                      'Total in cart is ${Formatters.inr(appState.cartTotal)}. '
                      'Say go to checkout, open cart, or search again.'
                  : (appState.cartError ?? 'Unable to add product to cart.');
              appState.recordVoiceExchange(
                userText: prompt,
                assistantText: reply,
                actionLabel: 'Go to Cart',
                actionRoute: AppConstants.routeCart,
              );
              await voice.speak(reply, context: context);
              return;
            }
            appState.recordVoiceExchange(
              userText: prompt,
              assistantText: 'Opening details for ${target.name}.',
            );
            await voice.speak('Opening ${target.name}.', context: context);
            if (mounted) {
              Navigator.pushNamed(
                context,
                AppConstants.routeProductDetails,
                arguments: target,
              );
            }
            return;
          }
        }
      }
    }

    voice.setProcessing('Thinking about "$prompt"...');

    final parsed = await appState.submitAssistantMessage(prompt);
    if (!mounted) return;
    _textController.clear();
    await voice.speak(parsed.spokenReply, context: context);

    if (fromVoice &&
        (appState.isBlindMode || appState.handsFreeVoiceControl) &&
        (parsed.intent == VoiceCommandIntent.openCart ||
            parsed.intent == VoiceCommandIntent.goToCheckout) &&
        parsed.suggestedRoute != null &&
        mounted) {
      Navigator.pushNamed(context, parsed.suggestedRoute!);
    }
  }

  Future<void> _toggleMicrophone() async {
    final voice = VoiceServiceScope.of(context);
    if (voice.isListening) {
      _pulseController.stop();
      await voice.stopListening();
      if (_recognizedSpeech.trim().isNotEmpty) {
        await _submitPrompt(_recognizedSpeech, fromVoice: true);
      }
      return;
    }

    await _startListeningNow();
  }

  double? _averageRating(List<Product> products) {
    final rated = products.where((p) => p.rating != null).toList();
    if (rated.isEmpty) return null;
    final total = rated.fold<double>(0, (sum, p) => sum + p.rating!);
    return total / rated.length;
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final state = voice.state;

    if (state != VoiceState.listening && _pulseController.isAnimating) {
      _pulseController.stop();
    }

    final (Color stateBg, Color stateFg, IconData stateIcon) = switch (state) {
      VoiceState.idle => (
          scheme.surfaceContainerHigh,
          scheme.onSurface,
          Icons.mic_none_rounded,
        ),
      VoiceState.listening => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          Icons.graphic_eq_rounded,
        ),
      VoiceState.processing => (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
          Icons.hourglass_top_rounded,
        ),
      VoiceState.speaking => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          Icons.volume_up_rounded,
        ),
      VoiceState.error => voice.isTimeoutError
          ? (
              isDark ? const Color(0xFF3A2F13) : const Color(0xFFFEF3C7),
              isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
              Icons.mic_off_outlined,
            )
          : (
              scheme.errorContainer,
              scheme.onErrorContainer,
              Icons.error_outline_rounded,
            ),
    };

    final messages = appState.conversationHistory;
    final int lastAssistantIdx =
        messages.lastIndexWhere((m) => !m.isUser);

    return Scaffold(
      backgroundColor: isDark ? scheme.surface : const Color(0xFFF6F8FA),
      appBar: AppBar(
        backgroundColor: isDark ? scheme.surface : Colors.white,
        surfaceTintColor: Colors.transparent,
        leadingWidth: 36,
        titleSpacing: 4,
        title: Row(
          children: [
            Icon(
              Icons.mic_rounded,
              color: isDark ? scheme.primary : _emerald,
              size: 20,
            ),
            const SizedBox(width: 6),
            const Flexible(
              child: Text(
                'VoiceMart Assistant',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        actions: [
          Semantics(
            button: true,
            label: 'Read last response aloud',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: InkWell(
                onTap: () => voice.speak(
                  appState.lastAssistantResponse,
                  context: context,
                ),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 38,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isDark ? scheme.surfaceContainerHigh : _emeraldLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (isDark ? scheme.primary : _emerald)
                          .withValues(alpha: 0.25),
                    ),
                  ),
                  child: Icon(
                    Icons.volume_up_rounded,
                    color: isDark ? scheme.primary : _emerald,
                    size: 19,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Semantics(
            button: true,
            toggled: appState.voiceOutputEnabled,
            label:
                'Auto-Voice ${appState.voiceOutputEnabled ? 'ON' : 'OFF'}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
              child: InkWell(
                onTap: () => appState
                    .setVoiceOutputEnabled(!appState.voiceOutputEnabled),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: appState.voiceOutputEnabled
                        ? (isDark ? scheme.primaryContainer : _emeraldLight)
                        : scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: appState.voiceOutputEnabled
                          ? (isDark ? scheme.primary : _emerald)
                          : scheme.outlineVariant,
                    ),
                  ),
                  child: Text(
                    appState.voiceOutputEnabled
                        ? 'Auto-Voice ON'
                        : 'Auto-Voice OFF',
                    style: textTheme.labelSmall?.copyWith(
                      color: appState.voiceOutputEnabled
                          ? (isDark ? scheme.onPrimaryContainer : _emerald)
                          : scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
              child: InputModeToggle(
                compact: true,
                fullVoiceActive: appState.handsFreeVoiceControl,
                onSelectManual: () => _setInputMode(fullVoice: false),
                onSelectFullVoice: () => _setInputMode(fullVoice: true),
              ),
            ),
            // Show diagnostics/status strip only when active, error, fallback error, or Blind Mode
            if (appState.isBlindMode ||
                (appState.usingAssistantFallback &&
                    appState.isAuthenticated) ||
                state != VoiceState.idle ||
                appState.isProcessingAssistant)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (appState.usingAssistantFallback &&
                        (appState.isAuthenticated || appState.isBlindMode)) ...[
                      const DemoDataBanner(
                        message:
                            'Offline Assistant: Showing quick catalog search results while reconnecting.',
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (appState.isBlindMode || state != VoiceState.idle)
                      Semantics(
                        liveRegion: true,
                        label:
                            'Assistant state: ${state.label}. ${voice.statusMessage ?? ''}',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: stateBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: Row(
                            children: [
                              ScaleTransition(
                                scale: state == VoiceState.listening
                                    ? _pulseController
                                    : const AlwaysStoppedAnimation(1.0),
                                child: Icon(stateIcon, color: stateFg, size: 20),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      voice.isTimeoutError
                                          ? 'Status: Waiting for voice'
                                          : 'Status: ${state.label}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: stateFg,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (voice.statusMessage != null &&
                                        voice.statusMessage!.isNotEmpty)
                                      Text(
                                        voice.statusMessage!,
                                        maxLines: 3,
                                        softWrap: true,
                                        style: textTheme.labelSmall?.copyWith(
                                          color: stateFg.withValues(alpha: 0.9),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (state == VoiceState.error)
                                IconButton(
                                  tooltip: 'Dismiss message',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    color: stateFg,
                                    size: 18,
                                  ),
                                  onPressed: voice.resetToIdle,
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (state == VoiceState.listening ||
                        state == VoiceState.processing ||
                        appState.isProcessingAssistant) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: state == VoiceState.listening &&
                                voice.soundLevel > 0
                            ? (voice.soundLevel / 10).clamp(0.1, 1.0)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),

            // Conversational Chat & Recommendation Feed
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  if (appState.isBlindMode) ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 54),
                        backgroundColor: state == VoiceState.listening
                            ? scheme.error
                            : scheme.primary,
                      ),
                      onPressed: _toggleMicrophone,
                      icon: Icon(
                        state == VoiceState.listening
                            ? Icons.stop_rounded
                            : Icons.mic_rounded,
                      ),
                      label: Text(
                        state == VoiceState.listening
                            ? 'Stop Listening'
                            : 'Tap Microphone to Speak',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: AccessibleButton(
                            label: 'Repeat Response',
                            icon: Icons.replay_rounded,
                            isPrimary: false,
                            onPressed: () => voice.speak(
                              appState.lastAssistantResponse,
                              context: context,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AccessibleButton(
                            label: voice.isPaused ? 'Resume' : 'Pause',
                            icon: voice.isPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            isPrimary: false,
                            onPressed: voice.isPaused
                                ? () => voice.resumeSpeaking(context: context)
                                : (voice.isSpeaking
                                    ? () => voice.pauseSpeaking()
                                    : null),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AccessibleButton(
                            label: 'Stop',
                            icon: Icons.volume_off_rounded,
                            isPrimary: false,
                            onPressed: voice.isSpeaking || voice.isPaused
                                ? () => voice.stopSpeaking()
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  ...List.generate(messages.length, (idx) {
                    final msg = messages[idx];
                    if (msg.isUser) {
                      return _UserBubble(
                        text: msg.text,
                        navyColor: isDark ? scheme.primary : _navy,
                        textColor: isDark ? scheme.onPrimary : Colors.white,
                      );
                    }

                    final bool showCombo = idx == lastAssistantIdx &&
                        msg.products.length >= 2 &&
                        (msg.budgetSummary != null ||
                            appState.lastAssistantPayload?.requirements.budget !=
                                null ||
                            appState.activePlan.items.isNotEmpty);

                    return _AssistantTurnSection(
                      message: msg,
                      avgRating: _averageRating(msg.products),
                      emerald: isDark ? scheme.primary : _emerald,
                      emeraldLight:
                          isDark ? scheme.primaryContainer : _emeraldLight,
                      navy: isDark ? scheme.primary : _navy,
                      showBudgetComboCard: showCombo,
                      budgetFeasible:
                          appState.lastAssistantPayload?.metadata.budgetFeasible,
                      budgetLimit:
                          appState.lastAssistantPayload?.requirements.budget,
                      onOpenProduct: (prod) => Navigator.pushNamed(
                        context,
                        AppConstants.routeProductDetails,
                        arguments: prod,
                      ),
                      onOpenRoute: (route) =>
                          Navigator.pushNamed(context, route),
                      onReviewInBag: () async {
                        for (final prod in msg.products.take(4)) {
                          if (prod.isAvailable) {
                            await appState.addToCartAsync(prod);
                          }
                        }
                        if (context.mounted) {
                          Navigator.pushNamed(context, AppConstants.routeCart);
                        }
                      },
                      onSwapItems: () => Navigator.pushNamed(
                        context,
                        AppConstants.routeShoppingPlan,
                      ),
                    );
                  }),

                  // Interactive Recommendation Navigator when RAG items are active
                  if (appState.currentRecommendation != null) ...[
                    const SizedBox(height: 8),
                    Card(
                      color: scheme.secondaryContainer.withValues(alpha: 0.45),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                'Recommendation ${appState.activeRecommendationIndex + 1} of ${appState.activeRecommendations.length}',
                                style: textTheme.titleMedium,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${appState.currentRecommendation!.product.name} — ${Formatters.inr(appState.currentRecommendation!.product.effectivePriceInr)} (${appState.currentRecommendation!.product.availability})',
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              appState.currentRecommendation!.conciseSpokenSummary,
                              style: textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.replay_rounded),
                                  label: const Text('Repeat Rec'),
                                  onPressed: () => voice.speak(
                                    appState
                                        .repeatCurrentRecommendationSpoken(),
                                    context: context,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.arrow_back_rounded),
                                  label: const Text('Previous'),
                                  onPressed: () => voice.speak(
                                    appState.previousRecommendationSpoken(),
                                    context: context,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.arrow_forward_rounded),
                                  label: const Text('Next'),
                                  onPressed: () => voice.speak(
                                    appState.nextRecommendationSpoken(),
                                    context: context,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.info_outline_rounded),
                                  label: const Text('Explain'),
                                  onPressed: () => voice.speak(
                                    appState
                                        .explainCurrentRecommendationSpoken(),
                                    context: context,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.compare_arrows_rounded),
                                  label: const Text('Compare'),
                                  onPressed: () => voice.speak(
                                    appState.compareActiveRecommendationsSpoken(),
                                    context: context,
                                  ),
                                ),
                                FilledButton.icon(
                                  icon: const Icon(
                                      Icons.add_shopping_cart_rounded),
                                  label: const Text('Add Recommended'),
                                  onPressed: appState.currentRecommendation!
                                          .product.isAvailable
                                      ? () async {
                                          final prod = appState
                                              .currentRecommendation!.product;
                                          final ok = await appState
                                              .addToCartAsync(prod);
                                          if (!context.mounted) return;
                                          final msg = ok
                                              ? '${prod.name} added to your cart.'
                                              : (appState.cartError ??
                                                  'Unable to add product.');
                                          await voice.speak(msg,
                                              context: context);
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  ],
                ),
              ),
            ),

            // Quick Suggestion Pills + Composer Bar
            Container(
              color: isDark ? scheme.surface : Colors.white,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _QuickPromptPill(
                          label: 'Chair, table & lamp under ₹10,000',
                          active: true,
                          emerald: isDark ? scheme.primary : _emerald,
                          emeraldLight:
                              isDark ? scheme.primaryContainer : _emeraldLight,
                          onTap: () => _submitPrompt(
                            'I need a chair, table and lamp under ₹10,000.',
                          ),
                        ),
                        const SizedBox(width: 8),
                        _QuickPromptPill(
                          label: 'Search for laptops',
                          active: false,
                          emerald: isDark ? scheme.primary : _emerald,
                          emeraldLight:
                              isDark ? scheme.primaryContainer : _emeraldLight,
                          onTap: () => _submitPrompt('Search for laptops'),
                        ),
                        const SizedBox(width: 8),
                        _QuickPromptPill(
                          label: 'Show cheaper alternatives',
                          active: false,
                          emerald: isDark ? scheme.primary : _emerald,
                          emeraldLight:
                              isDark ? scheme.primaryContainer : _emeraldLight,
                          onTap: () =>
                              _submitPrompt('Show cheaper alternatives'),
                        ),
                        const SizedBox(width: 8),
                        _QuickPromptPill(
                          label: 'Repeat my shopping plan',
                          active: false,
                          emerald: isDark ? scheme.primary : _emerald,
                          emeraldLight:
                              isDark ? scheme.primaryContainer : _emeraldLight,
                          onTap: () => _submitPrompt('Repeat my shopping plan'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? scheme.surfaceContainerHigh
                                : Colors.white,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: scheme.outlineVariant,
                            ),
                          ),
                          child: TextField(
                            controller: _textController,
                            textInputAction: TextInputAction.send,
                            onSubmitted: _submitPrompt,
                            decoration: const InputDecoration(
                              hintText: 'Type or tap mic to speak...',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: 'Send typed shopping command',
                        excludeSemantics: true,
                        child: Tooltip(
                          message: 'Send',
                          child: InkWell(
                            onTap: () => _submitPrompt(_textController.text),
                            customBorder: const CircleBorder(),
                            child: Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark ? scheme.primary : _navy,
                              ),
                              child: Icon(
                                Icons.send_rounded,
                                size: 20,
                                color: isDark ? scheme.onPrimary : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: state == VoiceState.listening
                            ? 'Stop listening'
                            : 'Tap microphone to speak',
                        excludeSemantics: true,
                        child: ScaleTransition(
                          scale: state == VoiceState.listening
                              ? _pulseController
                              : const AlwaysStoppedAnimation(1.0),
                          child: InkWell(
                            onTap: _toggleMicrophone,
                            customBorder: const CircleBorder(),
                            child: Container(
                              width: 52,
                              height: 52,
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: state == VoiceState.listening
                                    ? scheme.error
                                    : (isDark ? scheme.primary : _emerald),
                              ),
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  state == VoiceState.listening
                                      ? Icons.stop_rounded
                                      : Icons.mic_rounded,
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
          ],
        ),
      ),
      bottomNavigationBar: _AssistantBottomNav(
        cartCount: appState.cartCount,
        emerald: isDark ? scheme.primary : _emerald,
        onHome: () => Navigator.pushNamedAndRemoveUntil(
          context,
          AppConstants.routeHome,
          (route) => false,
        ),
        onBag: () => Navigator.pushNamed(context, AppConstants.routeCart),
        onProfile: () =>
            Navigator.pushNamed(context, AppConstants.routeSettings),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({
    required this.text,
    required this.navyColor,
    required this.textColor,
  });

  final String text;
  final Color navyColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Semantics(
          container: true,
          label: 'You said: $text',
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: navyColor,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(4),
              ),
            ),
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: textColor,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantTurnSection extends StatelessWidget {
  const _AssistantTurnSection({
    required this.message,
    required this.avgRating,
    required this.emerald,
    required this.emeraldLight,
    required this.navy,
    required this.showBudgetComboCard,
    required this.budgetFeasible,
    required this.budgetLimit,
    required this.onOpenProduct,
    required this.onOpenRoute,
    required this.onReviewInBag,
    required this.onSwapItems,
  });

  final VoiceMessage message;
  final double? avgRating;
  final Color emerald;
  final Color emeraldLight;
  final Color navy;
  final bool showBudgetComboCard;
  final bool? budgetFeasible;
  final double? budgetLimit;
  final ValueChanged<Product> onOpenProduct;
  final ValueChanged<String> onOpenRoute;
  final VoidCallback onReviewInBag;
  final VoidCallback onSwapItems;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final products = message.products;
    final double comboTotal = products.fold<double>(
      0,
      (sum, p) => sum + p.effectivePriceInr,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Main Assistant Card
        Semantics(
          liveRegion: true,
          label: 'Assistant said: ${message.text}',
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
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
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.id != 'init-1') ...[
                  Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 16,
                        color: message.isFallback ? scheme.error : emerald,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        products.isNotEmpty
                            ? 'AI RECOMMENDATION'
                            : 'VOICEMART ASSISTANT',
                        style: textTheme.labelSmall?.copyWith(
                          color: message.isFallback ? scheme.error : emerald,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (message.sourceLabel != null)
                        Flexible(
                          child: Text(
                            message.sourceLabel!,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelLarge?.copyWith(
                              color: message.isFallback
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (avgRating != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                size: 14,
                                color: Color(0xFFD97706),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${avgRating!.toStringAsFixed(2)} Avg',
                                style: const TextStyle(
                                  color: Color(0xFF92400E),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  message.text,
                  style: textTheme.bodyMedium?.copyWith(
                    height: 1.45,
                  ),
                ),
                if (message.budgetSummary != null &&
                    message.budgetSummary!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    message.budgetSummary!,
                    style: textTheme.labelMedium?.copyWith(
                      color: emerald,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (message.actionRoute != null &&
                    message.actionLabel != null) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => onOpenRoute(message.actionRoute!),
                    child: Text(message.actionLabel!),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Matched Product Strip (3-column visual cards)
        if (products.isNotEmpty) ...[
          LayoutBuilder(
            builder: (context, constraints) {
              const double gap = 8;
              final int cols = products.length == 1
                  ? 1
                  : (products.length == 2 ? 2 : 3);
              final double cardWidth =
                  (constraints.maxWidth - gap * (cols - 1)) / cols;
              final shown = products.take(6).toList();
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: shown.map((prod) {
                  final fullTitle = prod.brand != null
                      ? '${prod.brand} ${prod.name}'
                      : prod.name;
                  return SizedBox(
                    width: cardWidth,
                    child: Semantics(
                      button: true,
                      label:
                          'View ${prod.name}, priced at ${Formatters.inr(prod.effectivePriceInr)}, ${prod.availability}',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => onOpenProduct(prod),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? scheme.surfaceContainerHigh
                                : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color:
                                  scheme.outlineVariant.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Column(
                            children: [
                              ProductVisual(
                                product: prod,
                                height: cols == 1 ? 110 : 78,
                                width: double.infinity,
                                borderRadius: 10,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                fullTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              if (prod.rating != null)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      size: 13,
                                      color: Color(0xFFD97706),
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      prod.reviewCount > 0
                                          ? '${prod.rating!.toStringAsFixed(1)} (${prod.reviewCount})'
                                          : prod.rating!.toStringAsFixed(1),
                                      style: textTheme.labelSmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 3),
                              Text(
                                Formatters.inr(prod.effectivePriceInr),
                                style: textTheme.labelLarge?.copyWith(
                                  color: emerald,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 12),
        ],

        // Combo & Budget Summary Card
        if (showBudgetComboCard) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? scheme.surfaceContainerLow : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (budgetFeasible == false && budgetLimit != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDECEC),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Budget Alert: Some items exceed limit',
                            style: TextStyle(
                              color: Color(0xFFB42318),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          'Limit ${Formatters.inr(budgetLimit!)}',
                          style: const TextStyle(
                            color: Color(0xFFB42318),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: emeraldLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '#1 ${products.take(3).map((p) => p.name.split(' ').first).join(' + ')}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: emerald,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        avgRating != null
                            ? '★ ${avgRating!.toStringAsFixed(2)} • ${Formatters.inr(comboTotal)}'
                            : Formatters.inr(comboTotal),
                        style: TextStyle(
                          color: emerald,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                ...products.take(3).map(
                      (p) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLowest,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                p.rating != null
                                    ? '★ ${p.rating!.toStringAsFixed(1)} • ${Formatters.inr(p.effectivePriceInr)}'
                                    : Formatters.inr(p.effectivePriceInr),
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: navy,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onReviewInBag,
                        child: const Text('Review in Bag'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: emerald,
                          side: BorderSide(
                            color: emerald.withValues(alpha: 0.45),
                          ),
                          backgroundColor: emeraldLight.withValues(alpha: 0.5),
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onSwapItems,
                        child: const Text('Swap Item'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickPromptPill extends StatelessWidget {
  const _QuickPromptPill({
    required this.label,
    required this.active,
    required this.emerald,
    required this.emeraldLight,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color emerald;
  final Color emeraldLight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? emeraldLight : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? emerald.withValues(alpha: 0.4) : scheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? emerald : scheme.onSurface,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _AssistantBottomNav extends StatelessWidget {
  const _AssistantBottomNav({
    required this.cartCount,
    required this.emerald,
    required this.onHome,
    required this.onBag,
    required this.onProfile,
  });

  final int cartCount;
  final Color emerald;
  final VoidCallback onHome;
  final VoidCallback onBag;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? scheme.surface : Colors.white,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _BottomTab(
                icon: Icons.home_outlined,
                label: 'Home',
                active: false,
                activeColor: emerald,
                onTap: onHome,
              ),
              _BottomTab(
                icon: Icons.mic_rounded,
                label: 'Voice AI',
                active: true,
                activeColor: emerald,
                onTap: () {},
              ),
              _BottomTab(
                icon: Icons.shopping_bag_outlined,
                label: 'Bag',
                active: false,
                activeColor: emerald,
                badgeCount: cartCount,
                onTap: onBag,
              ),
              _BottomTab(
                icon: Icons.person_outline_rounded,
                label: 'Profile',
                active: false,
                activeColor: emerald,
                onTap: onProfile,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomTab extends StatelessWidget {
  const _BottomTab({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? activeColor : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: active,
      label: badgeCount > 0 ? '$label, $badgeCount items' : label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minWidth: 56, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 22, color: fg),
                  if (badgeCount > 0)
                    Positioned(
                      right: -8,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: activeColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
