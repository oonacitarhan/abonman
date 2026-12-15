import 'package:material_ui/material_ui.dart';

class Palette {
  const Palette(this.dark);
  final bool dark;
  Color get ground => Color(dark ? 0xff0b0f0d : 0xfff5f6f2);
  Color get surface => Color(dark ? 0xff121916 : 0xffffffff);
  Color get field => Color(dark ? 0xff19231e : 0xffecefe8);
  Color get pressed => Color(dark ? 0xff223029 : 0xffe1e6dc);
  Color get line => Color(dark ? 0x17e8f5ed : 0x1a101e16);
  Color get strong => Color(dark ? 0x29e8f5ed : 0x33101e16);
  Color get ink => Color(dark ? 0xfff2f6f3 : 0xff101a14);
  Color get secondary => Color(dark ? 0xffa4b5ac : 0xff44574c);
  Color get muted => Color(dark ? 0xff82968b : 0xff56695c);
  Color get accent => Color(dark ? 0xffb8f838 : 0xff1e6b38);
  Color get onAccent => Color(dark ? 0xff0b0f0d : 0xfff6faf7);
  Color get warning => Color(dark ? 0xfff5a623 : 0xff945600);
  Color get danger => Color(dark ? 0xfff56666 : 0xffc82828);
  Color get success => Color(dark ? 0xff34d399 : 0xff157a4b);
  Color get info => Color(dark ? 0xff56b4e9 : 0xff0e6b9e);
  Color tint(Color color) => color.withValues(alpha: dark ? .12 : .1);
}

TextStyle board(double size, {Color? color}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontWeight: FontWeight.w700,
  fontSize: size,
  letterSpacing: -size * .015,
  height: 1.1,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
);

ThemeData abonmanTheme(Brightness brightness) {
  final c = Palette(brightness == Brightness.dark);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: c.onAccent,
        primaryContainer: c.pressed,
        onPrimaryContainer: c.accent,
        secondary: c.accent,
        onSecondary: c.onAccent,
        secondaryContainer: c.pressed,
        onSecondaryContainer: c.accent,
        surface: c.surface,
        onSurface: c.ink,
        surfaceTint: Colors.transparent,
        onSurfaceVariant: c.secondary,
        surfaceContainerHighest: c.field,
        surfaceContainer: c.surface,
        surfaceContainerLow: c.field,
        outline: c.strong,
        outlineVariant: c.line,
        error: c.danger,
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  const label = TextStyle(
    fontFamily: 'Barlow',
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: color),
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: c.ground,
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      bodyMedium: TextStyle(
        color: c.ink,
        fontFamily: 'Barlow',
        fontSize: 16,
        height: 1.35,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      titleLarge: label.copyWith(
        color: c.ink,
        fontSize: 21,
        fontWeight: FontWeight.bold,
      ),
      titleMedium: label.copyWith(color: c.ink),
      bodySmall: TextStyle(
        fontFamily: 'Barlow',
        fontSize: 14,
        color: c.secondary,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.ground,
      foregroundColor: c.ink,
      centerTitle: false,
      scrolledUnderElevation: 0,
      titleTextStyle: label.copyWith(
        fontSize: 21,
        fontWeight: FontWeight.bold,
        color: c.ink,
      ),
    ),
    dividerTheme: DividerThemeData(space: 1, thickness: 1, color: c.line),
    listTileTheme: ListTileThemeData(
      iconColor: c.secondary,
      subtitleTextStyle: TextStyle(
        fontFamily: 'Barlow',
        fontSize: 14,
        color: c.secondary,
      ),
      titleTextStyle: label.copyWith(color: c.ink),
      minTileHeight: 56,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        foregroundColor: c.onAccent,
        minimumSize: const Size(48, 50),
        shape: shape,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 50),
        foregroundColor: c.ink,
        side: BorderSide(color: c.strong),
        shape: shape,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 48),
        shape: shape,
        textStyle: label,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.field,
      hintStyle: TextStyle(color: c.muted),
      labelStyle: TextStyle(color: c.secondary),
      border: border(c.strong),
      enabledBorder: border(c.strong),
      focusedBorder: border(c.accent),
      errorBorder: border(c.danger),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      dragHandleColor: c.strong,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: label.copyWith(color: c.ground),
      shape: shape,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.accent,
      unselectedLabelColor: c.secondary,
      labelStyle: label.copyWith(fontSize: 15),
      dividerColor: c.line,
      indicatorColor: c.accent,
    ),
  );
}
