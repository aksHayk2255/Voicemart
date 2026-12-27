import 'package:material_ui/material_ui.dart';

/// Accessible Material 3 text input with semantic labels, password toggle, and optional voice input.
class AccessibleTextField extends StatefulWidget {
  const AccessibleTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.keyboardType,
    this.obscureText = false,
    this.showPasswordToggle = false,
    this.validator,
    this.prefixIcon,
    this.onVoiceInput,
    this.textInputAction,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool showPasswordToggle;
  final String? Function(String?)? validator;
  final IconData? prefixIcon;
  final VoidCallback? onVoiceInput;
  final TextInputAction? textInputAction;
  final int maxLines;

  @override
  State<AccessibleTextField> createState() => _AccessibleTextFieldState();
}

class _AccessibleTextFieldState extends State<AccessibleTextField> {
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
  }

  @override
  Widget build(BuildContext context) {
    Widget? suffix;
    if (widget.showPasswordToggle && widget.obscureText) {
      suffix = IconButton(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: Icon(
          _obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        tooltip: _obscured
            ? 'Show ${widget.label}'
            : 'Hide ${widget.label}',
        onPressed: () => setState(() => _obscured = !_obscured),
      );
    } else if (widget.onVoiceInput != null) {
      suffix = IconButton(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const Icon(Icons.mic_none_rounded),
        tooltip: 'Dictate ${widget.label} by voice',
        onPressed: widget.onVoiceInput,
      );
    }

    return TextFormField(
      controller: widget.controller,
      keyboardType: widget.keyboardType,
      obscureText: _obscured,
      validator: widget.validator,
      textInputAction: widget.textInputAction,
      maxLines: _obscured ? 1 : widget.maxLines,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        prefixIcon:
            widget.prefixIcon != null ? Icon(widget.prefixIcon) : null,
        suffixIcon: suffix,
      ),
    );
  }
}
