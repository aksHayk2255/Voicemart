import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../widgets/accessible_button.dart';

/// Allows users to select between Blind Accessibility Mode and Regular Shopping Mode.
class AccessibilityModeScreen extends StatefulWidget {
  const AccessibilityModeScreen({super.key});

  @override
  State<AccessibilityModeScreen> createState() =>
      _AccessibilityModeScreenState();
}

class _AccessibilityModeScreenState extends State<AccessibilityModeScreen> {
  OperatingMode? _selectedMode;
  bool _announced = false;

  static const String _spokenSummary =
      'Select your shopping mode. Option 1: Blind Accessibility Mode, '
      'prioritizes spoken interaction, large controls, and TalkBack compatibility. '
      'Option 2: Regular Shopping Mode, conventional visual shopping interface.';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    _selectedMode ??= appState.operatingMode;

    if (!_announced) {
      _announced = true;
      final voice = VoiceServiceScope.of(context);
      if (appState.autoSpeakScreens) {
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

  Future<void> _confirmSelection() async {
    final mode = _selectedMode ?? OperatingMode.blindAccessibility;
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    await appState.setOperatingMode(mode);
    await appState.completeOnboarding();

    if (mode == OperatingMode.blindAccessibility && mounted) {
      await voice.speak(
        'Blind Accessibility Mode activated. Continuing to login.',
        context: context,
      );
    }

    if (!mounted) return;
    Navigator.pushNamed(context, AppConstants.routeLogin);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final voice = VoiceServiceScope.of(context);
    final selected = _selectedMode ?? OperatingMode.blindAccessibility;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose Experience Mode'),
        actions: [
          IconButton(
            tooltip: 'Read mode options aloud',
            icon: const Icon(Icons.volume_up_rounded),
            onPressed: () => voice.speak(_spokenSummary, context: context),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'How would you like to use VoiceMart AI?',
                  style: textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'You can switch between modes anytime in Settings.',
                style: textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
              _ModeCard(
                mode: OperatingMode.blindAccessibility,
                icon: Icons.accessibility_new_rounded,
                selected: selected == OperatingMode.blindAccessibility,
                highlights: const [
                  'Automatic spoken screen summaries via TTS',
                  'Android TalkBack semantic navigation',
                  'High-contrast theme & oversized touch targets',
                  'No dependency on visual browsing',
                ],
                onTap: () {
                  setState(
                    () => _selectedMode = OperatingMode.blindAccessibility,
                  );
                  voice.speak(
                    'Selected Blind Accessibility Mode.',
                    context: context,
                  );
                },
              ),
              const SizedBox(height: 16),
              _ModeCard(
                mode: OperatingMode.regularShopping,
                icon: Icons.storefront_rounded,
                selected: selected == OperatingMode.regularShopping,
                highlights: const [
                  'Conventional visual browsing layout',
                  'Search bar with optional voice microphone',
                  'Standard density cards and category chips',
                  'Full access to settings and accessibility tools',
                ],
                onTap: () {
                  setState(() => _selectedMode = OperatingMode.regularShopping);
                  voice.announceForTalkBack(
                    context,
                    'Selected Regular Shopping Mode.',
                  );
                },
              ),
              const SizedBox(height: 28),
              AccessibleButton(
                label: 'Continue with ${selected.shortLabel}',
                icon: Icons.check_circle_outline_rounded,
                onPressed: _confirmSelection,
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: 'Skip to Home Preview',
                isPrimary: false,
                onPressed: () async {
                  final appState = AppStateScope.of(context);
                  await appState.setOperatingMode(selected);
                  await appState.completeOnboarding();
                  if (!context.mounted) return;
                  Navigator.pushNamedAndRemoveUntil(
                    context,
                    AppConstants.routeHome,
                    (route) => false,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.mode,
    required this.icon,
    required this.selected,
    required this.highlights,
    required this.onTap,
  });

  final OperatingMode mode;
  final IconData icon;
  final bool selected;
  final List<String> highlights;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: '${mode.displayName}. ${mode.description}',
      hint: selected
          ? 'Currently selected'
          : 'Double tap to select ${mode.displayName}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer.withValues(alpha: 0.45)
                : scheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2.4 : 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 30,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      mode.displayName,
                      style: textTheme.titleLarge,
                    ),
                  ),
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? scheme.primary : scheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(mode.description, style: textTheme.bodyMedium),
              const SizedBox(height: 12),
              ...highlights.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(item, style: textTheme.bodyMedium),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
