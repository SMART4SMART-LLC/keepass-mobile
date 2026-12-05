// Visual design: a clean, flat look (white pages, thin dividers, no cards,
// little color) in the blue and gray of KeePass.
import 'package:material_ui/material_ui.dart';

class KpColors {
  static const blue = Color(0xFF2A5A9C); // KeePass blue
  static const blueDark = Color(0xFF1D406F);
  static const blueLight = Color(0xFFE4ECF6);
  static const gray = Color(0xFFF0F0F0); // KeePass window gray
  static const grayLine = Color(0xFFDADADA);
  static const grayText = Color(0xFF666666);
  static const text = Color(0xFF1E1E1E);
  static const warn = Color(0xFFB3261E);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: KpColors.blue,
    dynamicSchemeVariant: DynamicSchemeVariant.neutral,
  ).copyWith(
    primary: KpColors.blue,
    onPrimary: Colors.white,
    primaryContainer: KpColors.blueLight,
    onPrimaryContainer: KpColors.blueDark,
    secondary: KpColors.grayText,
    surface: Colors.white,
    onSurface: KpColors.text,
    onSurfaceVariant: KpColors.grayText,
    outline: KpColors.grayLine,
    outlineVariant: KpColors.grayLine,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: KpColors.gray,
    surfaceContainer: KpColors.gray,
    surfaceContainerHigh: KpColors.gray,
    surfaceContainerHighest: const Color(0xFFE6E6E6),
    error: KpColors.warn,
  );

  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final text = base.textTheme.apply(bodyColor: KpColors.text, displayColor: KpColors.text);

  return base.copyWith(
    scaffoldBackgroundColor: Colors.white,
    textTheme: text.copyWith(
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w500),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: KpColors.blue,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w500, color: Colors.white),
    ),
    dividerTheme: const DividerThemeData(color: KpColors.grayLine, thickness: 1, space: 1),
    listTileTheme: const ListTileThemeData(
      iconColor: KpColors.blue,
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
      minVerticalPadding: 10,
      subtitleTextStyle: TextStyle(color: KpColors.grayText, fontSize: 13.5),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: KpColors.blue,
      foregroundColor: Colors.white,
      elevation: 2,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: true,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: KpColors.blue,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
    popupMenuTheme: const PopupMenuThemeData(color: Colors.white),
    drawerTheme: const DrawerThemeData(backgroundColor: Colors.white),
  );
}
