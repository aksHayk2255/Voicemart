import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../widgets/accessible_button.dart';

/// Settings screen covering operating mode, voice, language, theme, TalkBack, and account.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final textTheme = Theme.of(context).textTheme;
    final talkBackActive = MediaQuery.accessibleNavigationOf(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Semantics(
              header: true,
              child: Text('Operating Mode', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appState.operatingMode.displayName,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      appState.operatingMode.description,
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 14),
                    SegmentedButton<OperatingMode>(
                      segments: const [
                        ButtonSegment(
                          value: OperatingMode.blindAccessibility,
                          label: Text('Accessibility'),
                          icon: Icon(Icons.accessibility_new_rounded),
                        ),
                        ButtonSegment(
                          value: OperatingMode.regularShopping,
                          label: Text('Regular'),
                          icon: Icon(Icons.shopping_bag_outlined),
                        ),
                      ],
                      selected: {appState.operatingMode},
                      onSelectionChanged: (selection) async {
                        final mode = selection.first;
                        await appState.setOperatingMode(mode);
                        if (context.mounted) {
                          voice.announceForTalkBack(
                            context,
                            'Switched to ${mode.displayName}',
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text('Voice & Speech', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Voice Output (TTS)'),
                    subtitle: const Text(
                      'Enable spoken assistant responses and product readouts',
                    ),
                    value: appState.voiceOutputEnabled,
                    onChanged: (enabled) async {
                      await appState.setVoiceOutputEnabled(enabled);
                      voice.setVoiceOutputEnabled(enabled);
                    },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Auto-Speak Screen Summaries'),
                    subtitle: const Text(
                      'Automatically read screen context when navigating',
                    ),
                    value: appState.autoSpeakScreens,
                    onChanged: appState.setAutoSpeakScreens,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Full Voice Control (Hands-Free)'),
                    subtitle: const Text(
                      'Automatically listens after each reply for hands-free navigation from search to checkout',
                    ),
                    value: appState.handsFreeVoiceControl,
                    onChanged: (enabled) async {
                      voice.setHandsFreeEnabled(enabled);
                      if (enabled) {
                        voice.setVoiceOutputEnabled(true);
                      } else {
                        await voice.stopListening();
                      }
                      await appState.setHandsFreeVoiceControl(enabled);
                    },
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Speech Language',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Semantics(
                          label: 'Speech Language selector',
                          child: DropdownButtonFormField<String>(
                            initialValue: appState.speechLanguage,
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                            ),
                            items: AppConstants.supportedLanguages.entries
                                .map(
                                  (entry) => DropdownMenuItem<String>(
                                    value: entry.key,
                                    child: Text(entry.value),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) async {
                              if (value == null) return;
                              await appState.setSpeechLanguage(value);
                              await voice.setLanguage(value);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Speech Rate: ${appState.speechRate.toStringAsFixed(2)}',
                          style: textTheme.titleMedium,
                        ),
                        Slider(
                          value: appState.speechRate,
                          min: 0.25,
                          max: 1.0,
                          divisions: 6,
                          label: appState.speechRate.toStringAsFixed(2),
                          onChanged: (value) async {
                            await appState.setSpeechRate(value);
                            await voice.updateSpeechRate(value);
                          },
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Voice Pitch: ${appState.speechPitch.toStringAsFixed(2)}',
                          style: textTheme.titleMedium,
                        ),
                        Slider(
                          value: appState.speechPitch,
                          min: 0.5,
                          max: 1.5,
                          divisions: 4,
                          label: appState.speechPitch.toStringAsFixed(2),
                          onChanged: (value) async {
                            await appState.setSpeechPitch(value);
                            await voice.updatePitch(value);
                          },
                        ),
                        AccessibleButton(
                          label: 'Test Spoken Voice',
                          icon: Icons.record_voice_over_rounded,
                          isPrimary: false,
                          onPressed: () => voice.speak(
                            'This is a VoiceMart AI speech rate test.',
                            context: context,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text('Theme', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('Light'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text('Dark'),
                    ),
                  ],
                  selected: {appState.themeMode},
                  onSelectionChanged: (selection) {
                    appState.setThemeMode(selection.first);
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text('TalkBack Information', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'System Accessible Navigation: ${talkBackActive ? 'Active' : 'Inactive'}',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'VoiceMart AI exposes explicit labels, button roles, live-region announcements, and >= 48dp touch targets for Android TalkBack. Swipe right/left to move focus and double-tap to activate.',
                      style: textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text('Account & Sync', style: textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      appState.isSignedIn
                          ? 'Signed in as ${appState.userName ?? ''} (${appState.userEmail})'
                          : 'Browsing as Guest (Unauthenticated)',
                      style: textTheme.titleMedium,
                    ),
                    if (appState.userPhone != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Phone: ${appState.userPhone}',
                        style: textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (appState.isSignedIn) ...[
                      AccessibleButton(
                        label: 'Sync Preferences Now',
                        icon: Icons.sync_rounded,
                        isPrimary: false,
                        onPressed: () async {
                          await appState.syncPreferencesToBackend();
                          if (context.mounted) {
                            const msg = 'Preferences synced.';
                            if (appState.isBlindMode) {
                              await voice.speak(msg, context: context);
                            } else {
                              voice.announceForTalkBack(context, msg);
                            }
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      AccessibleButton(
                        label: 'Sign Out',
                        icon: Icons.logout_rounded,
                        isPrimary: false,
                        onPressed: () async {
                          await appState.logout();
                          if (!context.mounted) return;
                          Navigator.pushNamedAndRemoveUntil(
                            context,
                            AppConstants.routeLogin,
                            (route) => false,
                          );
                        },
                      ),
                    ] else
                      AccessibleButton(
                        label: 'Sign In or Create Account',
                        icon: Icons.login_rounded,
                        isPrimary: false,
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppConstants.routeLogin,
                        ),
                      ),
                    if (appState.isSignedIn) ...[
                      const Divider(height: 24),
                      Semantics(
                        header: true,
                        child: Text(
                          'Recommendation Personalization',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        appState.recommendationPreferences != null
                            ? 'Preferred categories: ${appState.recommendationPreferences!.preferredCategories.isEmpty ? 'None saved' : appState.recommendationPreferences!.preferredCategories.join(', ')}'
                            : 'Manage your non-sensitive product recommendation preferences.',
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Personalized Recommendations'),
                        subtitle: const Text(
                          'Use saved categories, brands, and budget for ranking',
                        ),
                        value: appState.recommendationPreferences
                                ?.personalizationEnabled ??
                            true,
                        onChanged: (enabled) async {
                          await appState.saveRecommendationPreferences(
                            personalizationEnabled: enabled,
                          );
                          if (context.mounted) {
                            final msg = enabled
                                ? 'Personalized recommendations enabled.'
                                : 'Personalized recommendations disabled.';
                            if (appState.isBlindMode) {
                              await voice.speak(msg, context: context);
                            } else {
                              voice.announceForTalkBack(context, msg);
                            }
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      AccessibleButton(
                        label: 'Reset Personalization Data',
                        icon: Icons.restart_alt_rounded,
                        isPrimary: false,
                        onPressed: () async {
                          final ok =
                              await appState.resetRecommendationPersonalization();
                          if (context.mounted) {
                            final msg = ok
                                ? 'Recommendation personalization preferences have been reset.'
                                : 'Unable to reset personalization right now.';
                            if (appState.isBlindMode) {
                              await voice.speak(msg, context: context);
                            } else {
                              voice.announceForTalkBack(context, msg);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(msg)),
                              );
                            }
                          }
                        },
                      ),
                    ],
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
