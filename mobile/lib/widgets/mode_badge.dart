import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/state/app_state.dart';

/// Displays the active operating mode with a >= 48dp accessible touch target.
class ModeBadge extends StatelessWidget {
  const ModeBadge({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isBlind = appState.isBlindMode;

    return Semantics(
      button: true,
      label: 'Current mode: ${appState.operatingMode.displayName}',
      hint: 'Double tap to switch between Blind Accessibility and Regular Shopping modes',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap ??
              () => Navigator.pushNamed(context, AppConstants.routeModeSelection),
          child: Center(
            widthFactor: 1.0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isBlind
                    ? scheme.primaryContainer
                    : scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isBlind ? scheme.primary : scheme.secondary,
                  width: 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isBlind
                        ? Icons.accessibility_new_rounded
                        : Icons.shopping_bag_outlined,
                    size: 18,
                    color: isBlind
                        ? scheme.onPrimaryContainer
                        : scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      appState.operatingMode.shortLabel,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: isBlind
                                ? scheme.onPrimaryContainer
                                : scheme.onSecondaryContainer,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
