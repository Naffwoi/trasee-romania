import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'colors.dart';
import 'hiiko_tokens.dart';
import 'outdoor_tokens.dart';

export 'outdoor_tokens.dart';

class AppTheme {
  static ThemeData get lightTheme => createTheme(Brightness.light);

  static ThemeData get darkTheme => createTheme(Brightness.dark);

  static ThemeData get sunTheme =>
      createTheme(Brightness.light, sunMode: true);

  static const TextStyle _buttonTextStyle = TextStyle(
    fontFamily: HiikoTokens.fontFamily,
    fontWeight: FontWeight.w700,
  );

  static const TextTheme _baseTextTheme = TextTheme(
    headlineMedium: TextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.02 * 28,
    ),
    titleLarge: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.01 * 22,
    ),
    bodyMedium: TextStyle(fontSize: 15),
  );

  /// Overlays high-contrast [OutdoorTokens.sun] onto [base] when Sun Mode is
  /// enabled.
  static ThemeData applySunMode(ThemeData base) {
    const sun = OutdoorTokens.sun();
    final retainedExtensions = base.extensions.values
        .where((ext) => ext is! OutdoorTokens)
        .toList();

    return base.copyWith(
      brightness: Brightness.light,
      scaffoldBackgroundColor: sun.canvas,
      textTheme: base.textTheme.apply(
        bodyColor: sun.inkPrimary,
        displayColor: sun.inkPrimary,
      ),
      colorScheme: base.colorScheme.copyWith(
        brightness: Brightness.light,
        primary: sun.actionPrimary,
        onPrimary: sun.onActionPrimary,
        secondary: HiikoTokens.mint,
        onSecondary: sun.inkPrimary,
        surface: sun.canvas,
        onSurface: sun.inkPrimary,
        error: sun.statusDanger,
        onError: Colors.white,
        errorContainer: AppColors.errorContainerLight,
        onErrorContainer: AppColors.onErrorContainerLight,
        outline: sun.hairlineBorder,
        outlineVariant: sun.hairlineBorder,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: sun.canvas,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: sun.hairlineBorder,
            width: sun.borderWidth,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: sun.hairlineBorder,
            width: sun.borderWidth,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: sun.actionPrimary, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: sun.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: sun.actionPrimary,
          foregroundColor: sun.onActionPrimary,
          minimumSize: const Size(0, 54),
          shape: const StadiumBorder(),
          textStyle: _buttonTextStyle,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: sun.actionPrimary,
          foregroundColor: sun.onActionPrimary,
          minimumSize: const Size(0, 54),
          shape: const StadiumBorder(),
          textStyle: _buttonTextStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: sun.actionPrimary,
          side: BorderSide(color: sun.actionPrimary, width: 1.5),
          shape: const StadiumBorder(),
          textStyle: _buttonTextStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: sun.inkPrimary),
      ),
      dividerTheme: base.dividerTheme.copyWith(
        color: sun.hairlineBorder,
        thickness: sun.borderWidth,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: sun.actionPrimary,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? sun.actionPrimary
              : sun.hairlineBorder,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      extensions: [...retainedExtensions, sun],
    );
  }

  static ThemeData createTheme(
    Brightness brightness, {
    bool sunMode = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final outdoorTokens = isDark
        ? const OutdoorTokens.dark()
        : const OutdoorTokens.light();

    final primary = isDark ? AppColors.primaryDark : AppColors.primaryLight;
    final onPrimary = isDark ? HiikoTokens.darkOnPrimary : Colors.white;
    final secondary = isDark
        ? AppColors.secondaryDark
        : AppColors.secondaryLight;
    final onSecondary = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final onSurface = isDark ? AppColors.contentDark : AppColors.contentLight;
    final inputBorderColor = isDark
        ? AppColors.inputBorderDark
        : AppColors.inputBorderLight;

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: HiikoTokens.fontFamily,
      scaffoldBackgroundColor: isDark
          ? HiikoTokens.darkBackground
          : HiikoTokens.sage,
      textTheme: _baseTextTheme,

      colorScheme: ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: onPrimary,
        secondary: secondary,
        onSecondary: onSecondary,
        surface: surface,
        onSurface: onSurface,
        error: isDark ? AppColors.errorDark : AppColors.errorLight,
        onError: isDark ? AppColors.onErrorDark : AppColors.onErrorLight,
        errorContainer: isDark
            ? AppColors.errorContainerDark
            : AppColors.errorContainerLight,
        onErrorContainer: isDark
            ? AppColors.onErrorContainerDark
            : AppColors.onErrorContainerLight,
        outline: inputBorderColor,
        outlineVariant: isDark ? HiikoTokens.darkBorder : HiikoTokens.border,
      ),

      extensions: [outdoorTokens],

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: inputBorderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: inputBorderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),

      cardTheme: CardThemeData(
        color: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size(0, 54),
          shape: const StadiumBorder(),
          textStyle: _buttonTextStyle,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size(0, 54),
          shape: const StadiumBorder(),
          textStyle: _buttonTextStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: primary, width: 1.5),
          shape: const StadiumBorder(),
          textStyle: _buttonTextStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: onSurface),
      ),

      dividerTheme: DividerThemeData(
        color: isDark ? HiikoTokens.darkBorder : HiikoTokens.border,
        thickness: 1,
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : (isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong),
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),

      sliderTheme: SliderThemeData(
        showValueIndicator: ShowValueIndicator.onDrag,
        activeTrackColor: primary,
        inactiveTrackColor: isDark
            ? HiikoTokens.darkBorder
            : HiikoTokens.border,
        thumbColor: Colors.white,
        trackHeight: 4,
      ),

      // One back arrow on every platform. Without this, AppBar's implied
      // leading and BackButton render the Cupertino chevron on iOS; explicit
      // back buttons use BackButtonIcon so they pick this up too.
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) =>
            const FaIcon(FontAwesomeIcons.arrowLeft, size: 18),
      ),
    );

    return sunMode ? applySunMode(base) : base;
  }
}
