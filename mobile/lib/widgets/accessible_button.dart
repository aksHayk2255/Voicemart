import 'package:material_ui/material_ui.dart';

/// Accessible Material 3 button with generous touch targets and TalkBack semantics.
class AccessibleButton extends StatelessWidget {
  const AccessibleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.semanticHint,
    this.isPrimary = true,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? semanticHint;
  final bool isPrimary;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final child = icon != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(child: Icon(icon, size: 22)),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          )
        : Text(label, textAlign: TextAlign.center);

    final button = isPrimary
        ? FilledButton(
            onPressed: onPressed,
            child: child,
          )
        : OutlinedButton(
            onPressed: onPressed,
            child: child,
          );

    return MergeSemantics(
      child: Semantics(
        hint: semanticHint,
        child: expand
            ? SizedBox(
                width: double.infinity,
                child: button,
              )
            : button,
      ),
    );
  }
}
