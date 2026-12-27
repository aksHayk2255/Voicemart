import 'package:material_ui/material_ui.dart';

/// Centralized Material Design 3 theme configuration for VoiceMart AI.
///
/// Colors are chosen to maintain strong WCAG AA/AAA contrast in both light
/// and dark themes, supporting low-vision users as well as regular visual shoppers.
class AppTheme {
  AppTheme._();

  static const Color _seedColor = Color(0xFF0D7A5F);
  static const Color _accentTeal = Color(0xFF0F243E);

  static ThemeData light({bool highContrastMode = false}) {
    final ColorScheme baseScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      secondary: _accentTeal,
      brightness: Brightness.light,
    );

    final ColorScheme colorScheme = highContrastMode
        ? baseScheme.copyWith(
            primary: const Color(0xFF003B99),
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: const Color(0xFF0A0A0A),
            onSurfaceVariant: const Color(0xFF2B2B2B),
            outline: const Color(0xFF1F1F1F),
          )
        : baseScheme.copyWith(
            primary: const Color(0xFF0D7A5F),
            onPrimary: Colors.white,
            secondary: const Color(0xFF0F243E),
            onSecondary: Colors.white,
            surface: const Color(0xFFF7FAF9),
            surfaceContainerLowest: Colors.white,
            surfaceContainerLow: Colors.white,
          );

    return _buildTheme(colorScheme, highContrastMode: highContrastMode);
  }

  static ThemeData dark({bool highContrastMode = false}) {
    final ColorScheme baseScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF8AB4F8),
      secondary: const Color(0xFF4FD8EB),
      brightness: Brightness.dark,
    );

    final ColorScheme colorScheme = highContrastMode
        ? baseScheme.copyWith(
            primary: const Color(0xFFA8C7FA),
            onPrimary: const Color(0xFF001D35),
            surface: const Color(0xFF0D0F12),
            onSurface: Colors.white,
            onSurfaceVariant: const Color(0xFFE5E7EB),
            outline: const Color(0xFFD0D5DD),
          )
        : baseScheme;

    return _buildTheme(colorScheme, highContrastMode: highContrastMode);
  }

  static ThemeData _buildTheme(
    ColorScheme colorScheme, {
    required bool highContrastMode,
  }) {
    final double minTouchHeight = highContrastMode ? 60.0 : 52.0;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      visualDensity: VisualDensity.standard,
      textTheme: _textTheme(colorScheme, highContrastMode: highContrastMode),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: TextStyle(
          fontSize: highContrastMode ? 22 : 20,
          fontWeight: FontWeight.w700,
          color: colorScheme.onSurface,
          letterSpacing: -0.2,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: Size(120, minTouchHeight),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: TextStyle(
            fontSize: highContrastMode ? 18 : 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(120, minTouchHeight),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: TextStyle(
            fontSize: highContrastMode ? 18 : 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(120, minTouchHeight),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          side: BorderSide(
            color: colorScheme.outline,
            width: highContrastMode ? 2.0 : 1.2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: TextStyle(
            fontSize: highContrastMode ? 18 : 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: colorScheme.outline,
            width: highContrastMode ? 1.8 : 1.0,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: colorScheme.outline,
            width: highContrastMode ? 1.8 : 1.0,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: colorScheme.primary,
            width: 2.4,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 1,
        shadowColor: colorScheme.shadow.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant,
            width: highContrastMode ? 1.8 : 1.0,
          ),
        ),
      ),
    );
  }

  static TextTheme _textTheme(
    ColorScheme colorScheme, {
    required bool highContrastMode,
  }) {
    final double scale = highContrastMode ? 1.08 : 1.0;
    return TextTheme(
      headlineLarge: TextStyle(
        fontSize: 30 * scale,
        fontWeight: FontWeight.w800,
        color: colorScheme.onSurface,
        height: 1.2,
      ),
      headlineMedium: TextStyle(
        fontSize: 24 * scale,
        fontWeight: FontWeight.w700,
        color: colorScheme.onSurface,
        height: 1.25,
      ),
      titleLarge: TextStyle(
        fontSize: 20 * scale,
        fontWeight: FontWeight.w700,
        color: colorScheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 17 * scale,
        fontWeight: FontWeight.w600,
        color: colorScheme.onSurface,
      ),
      bodyLarge: TextStyle(
        fontSize: 16 * scale,
        fontWeight: FontWeight.w400,
        color: colorScheme.onSurface,
        height: 1.45,
      ),
      bodyMedium: TextStyle(
        fontSize: 14 * scale,
        fontWeight: FontWeight.w400,
        color: colorScheme.onSurfaceVariant,
        height: 1.4,
      ),
      labelLarge: TextStyle(
        fontSize: 15 * scale,
        fontWeight: FontWeight.w600,
        color: colorScheme.onSurface,
      ),
    );
  }
}
