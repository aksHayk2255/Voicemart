import 'package:material_ui/material_ui.dart';

/// Quick segmented switch letting any shopper toggle between
/// Manual Input (typing & visual browsing) and Full Voice Control (hands-free).
class InputModeToggle extends StatelessWidget {
  const InputModeToggle({
    super.key,
    required this.fullVoiceActive,
    required this.onSelectManual,
    required this.onSelectFullVoice,
    this.compact = false,
  });

  final bool fullVoiceActive;
  final VoidCallback onSelectManual;
  final VoidCallback onSelectFullVoice;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const Color emerald = Color(0xFF0D7A5F);
    final Color activeColor = isDark ? scheme.primary : emerald;

    return Container(
      padding: EdgeInsets.all(compact ? 3 : 4),
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainerHigh : const Color(0xFFEEF2F6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentButton(
              label: compact ? 'Manual' : 'Manual Input',
              icon: Icons.keyboard_outlined,
              selected: !fullVoiceActive,
              activeColor: activeColor,
              compact: compact,
              semanticHint:
                  'Switch to regular typing and visual shopping mode without continuous microphone listening',
              onTap: onSelectManual,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SegmentButton(
              label: compact ? 'Full Voice' : 'Full Voice Control',
              icon: Icons.record_voice_over_rounded,
              selected: fullVoiceActive,
              activeColor: activeColor,
              compact: compact,
              semanticHint:
                  'Switch to hands-free continuous voice control from search to checkout',
              onTap: onSelectFullVoice,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.activeColor,
    required this.compact,
    required this.semanticHint,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final bool compact;
  final String semanticHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = selected
        ? (isDark ? scheme.onPrimary : Colors.white)
        : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      hint: semanticHint,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: BoxConstraints(minHeight: compact ? 38 : 46),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: selected ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: compact ? 16 : 19, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: compact ? 12 : 13,
                    fontWeight: FontWeight.w700,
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
