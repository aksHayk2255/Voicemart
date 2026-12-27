import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../widgets/accessible_button.dart';

/// Welcome screen introducing VoiceMart AI with direct entry points.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _announced = false;

  static const String _spokenSummary =
      'Welcome to VoiceMart AI, your voice-first shopping assistant. '
      'Choose Start Shopping to select Blind Accessibility Mode or Regular Shopping Mode, '
      'or choose Sign In or Create Account.';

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
              _spokenSummary,
              autoSpeakScreens: appState.autoSpeakScreens,
            );
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final voice = VoiceServiceScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        actions: [
          IconButton(
            tooltip: 'Speak welcome instructions',
            icon: const Icon(Icons.volume_up_rounded),
            onPressed: () => voice.speak(_spokenSummary, context: context),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 48,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Shop Independently With Your Voice',
                            style: textTheme.headlineLarge,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Describe what you need in natural speech, set a total budget, review spoken product comparisons, and complete checkout independently.',
                          style: textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 20),
                        _FeatureTile(
                          icon: Icons.record_voice_over_rounded,
                          title: 'Voice-First Navigation',
                          description:
                              'Designed for TalkBack, spoken screen summaries, and hands-free shopping.',
                          color: scheme.primaryContainer,
                          iconColor: scheme.onPrimaryContainer,
                        ),
                        const SizedBox(height: 12),
                        _FeatureTile(
                          icon: Icons.playlist_add_check_rounded,
                          title: 'Budget-Aware Shopping Plans',
                          description:
                              'Build multi-item bundles under your target budget and swap items anytime.',
                          color: scheme.secondaryContainer,
                          iconColor: scheme.onSecondaryContainer,
                        ),
                        const SizedBox(height: 12),
                        _FeatureTile(
                          icon: Icons.storefront_rounded,
                          title: 'Two Complete Experiences',
                          description:
                              'Choose Blind Accessibility Mode or Regular Shopping Mode.',
                          color: scheme.tertiaryContainer,
                          iconColor: scheme.onTertiaryContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AccessibleButton(
                          label: 'Start Shopping',
                          icon: Icons.arrow_forward_rounded,
                          semanticHint:
                              'Opens Blind Accessibility and Regular Shopping mode selection',
                          onPressed: () {
                            Navigator.pushNamed(
                              context,
                              AppConstants.routeModeSelection,
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        AccessibleButton(
                          label: 'Sign In',
                          icon: Icons.login_rounded,
                          isPrimary: false,
                          semanticHint: 'Opens the Sign In screen',
                          onPressed: () {
                            Navigator.pushNamed(
                              context,
                              AppConstants.routeLogin,
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        AccessibleButton(
                          label: 'Create Account',
                          icon: Icons.person_add_alt_1_rounded,
                          isPrimary: false,
                          semanticHint: 'Opens the Create Account screen',
                          onPressed: () {
                            Navigator.pushNamed(
                              context,
                              AppConstants.routeRegister,
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.description,
    required this.color,
    required this.iconColor,
  });

  final IconData icon;
  final String title;
  final String description;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$title. $description',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: iconColor, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
