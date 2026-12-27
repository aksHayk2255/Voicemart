/// Currency and accessibility formatting helpers for VoiceMart AI.
class Formatters {
  Formatters._();

  /// Formats an integer or double INR price using Indian comma grouping (e.g. `₹9,500`).
  static String inr(num amount) {
    final int rounded = amount.round();
    final bool negative = rounded < 0;
    final String digits = rounded.abs().toString();

    if (digits.length <= 3) {
      return '${negative ? '-' : ''}₹$digits';
    }

    final String lastThree = digits.substring(digits.length - 3);
    final String remaining = digits.substring(0, digits.length - 3);
    final StringBuffer buffer = StringBuffer();

    for (int i = 0; i < remaining.length; i++) {
      final int posFromRight = remaining.length - i;
      buffer.write(remaining[i]);
      if (posFromRight > 1 && posFromRight % 2 == 1) {
        buffer.write(',');
      }
    }
    buffer.write(',');
    buffer.write(lastThree);

    return '${negative ? '-' : ''}₹${buffer.toString()}';
  }
}
