import 'package:material_ui/material_ui.dart';

import '../core/services/voice_service.dart';

/// Persistent voice interaction dock with a large touch target for TalkBack and voice control.
class VoiceCommandBar extends StatelessWidget {
  const VoiceCommandBar({
    super.key,
    required this.onTranscript,
    this.onPartialTranscript,
    this.summaryText,
  });

  final ValueChanged<String> onTranscript;
  final ValueChanged<String>? onPartialTranscript;
  final String? summaryText;

  @override
  Widget build(BuildContext context) {
    final voice = VoiceServiceScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: voice.isListening
                    ? 'Stop listening'
                    : 'Speak shopping command',
                hint: voice.isListening
                    ? 'Double tap to stop microphone recording'
                    : 'Double tap to start voice recognition',
                excludeSemantics: true,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 60),
                    backgroundColor: voice.isListening
                        ? scheme.error
                        : scheme.primary,
                    foregroundColor: voice.isListening
                        ? scheme.onError
                        : scheme.onPrimary,
                  ),
                  onPressed: () async {
                    if (voice.isListening) {
                      await voice.stopListening();
                      final captured = voice.lastRecognizedText.trim();
                      if (captured.isNotEmpty) {
                        onTranscript(captured);
                      }
                      return;
                    }
                    final started = await voice.startListening(
                      context: context,
                      onTranscript: (partial) {
                        onPartialTranscript?.call(partial);
                      },
                      onFinalTranscript: onTranscript,
                    );
                    if (!started && context.mounted) {
                      final message = voice.statusMessage ??
                          'Speech recognition unavailable on this device.';
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(message)),
                      );
                    }
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        voice.isListening
                            ? Icons.stop_rounded
                            : Icons.mic_rounded,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          voice.isListening
                              ? 'Stop Listening'
                              : 'Speak Command',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (summaryText != null) ...[
              const SizedBox(width: 12),
              Semantics(
                button: true,
                label: 'Repeat spoken screen summary',
                hint: 'Double tap to hear a summary of this screen',
                excludeSemantics: true,
                child: IconButton.filledTonal(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(60, 60),
                  ),
                  onPressed: () => voice.speak(summaryText!, context: context),
                  tooltip: 'Speak screen summary',
                  icon: const Icon(Icons.volume_up_rounded, size: 26),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
