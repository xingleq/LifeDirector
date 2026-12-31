import 'package:flutter/material.dart';

bool isNight(DateTime now) => now.hour < 7 || now.hour >= 19;
DateTime nextBoundary(DateTime now) => DateTime(
  now.year,
  now.month,
  now.day,
  now.hour < 7
      ? 7
      : now.hour < 19
      ? 19
      : 24,
);

ThemeData journalTheme(bool night) {
  final bg = night ? const Color(0xff1a1829) : const Color(0xfffffbf6);
  final paper = night ? const Color(0xff272439) : Colors.white;
  final accent = night ? const Color(0xffc3a6ff) : const Color(0xffb54322);
  final ink = night ? const Color(0xfffcf5ff) : const Color(0xff392a26);
  final wash = night ? const Color(0xff352f4c) : const Color(0xfffcede1);
  final muted = night ? const Color(0xffc1b8d1) : const Color(0xff796a62);
  final line = night ? const Color(0xff463f57) : const Color(0xffebdfd5);
  final scheme = ColorScheme.fromSeed(
    seedColor: night ? const Color(0xff7051a0) : const Color(0xffdf7340),
    brightness: night ? Brightness.dark : Brightness.light,
    surface: bg,
    onSurface: ink,
    primary: accent,
    onPrimary: night ? const Color(0xff261b43) : Colors.white,
    surfaceContainerLow: paper,
    surfaceContainerHighest: wash,
    primaryContainer: wash,
    onPrimaryContainer: ink,
    onSurfaceVariant: muted,
    outlineVariant: line,
    surfaceContainer: paper,
    surfaceContainerHigh: paper,
    secondaryContainer: wash,
    onSecondaryContainer: accent,
  );
  const corners = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(18)),
  );
  TextStyle heading(double size) => TextStyle(
    fontFamily: 'serif',
    fontFamilyFallback: const ['Noto Serif CJK SC'],
    fontSize: size,
    fontWeight: FontWeight.w700,
    height: 1.35,
    letterSpacing: .5,
    color: ink,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    textTheme: TextTheme(
      headlineLarge: heading(31),
      headlineSmall: heading(24),
      titleLarge: heading(21),
      titleMedium: heading(17),
      bodySmall: TextStyle(color: muted, height: 1.55),
      bodyMedium: TextStyle(color: ink, height: 1.55),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: heading(21),
      actionsIconTheme: IconThemeData(size: 22, color: ink),
    ),
    cardTheme: CardThemeData(
      color: paper,
      shape: corners,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: accent,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
      subtitleTextStyle: TextStyle(color: muted, height: 1.5, fontSize: 13),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: paper,
      selectedColor: wash,
      checkmarkColor: accent,
      side: BorderSide(color: line),
      shape: const StadiumBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: paper,
      shape: corners,
      elevation: 5,
      shadowColor: Colors.black38,
    ),
    dialogTheme: DialogThemeData(backgroundColor: paper, shape: corners),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: bg,
      dragHandleColor: muted.withAlpha(100),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: .8),
    dividerColor: line,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accent,
      selectionColor: accent.withAlpha(60),
    ),
  );
}

class JournalDay extends InheritedWidget {
  const JournalDay(this.today, {super.key, required super.child});
  final DateTime today;
  static DateTime of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<JournalDay>()?.today ??
      DateTime.now();
  @override
  bool updateShouldNotify(JournalDay old) =>
      !DateUtils.isSameDay(old.today, today);
}

class LifeMark extends StatelessWidget {
  const LifeMark({super.key});
  @override
  Widget build(BuildContext context) => Image.asset(
    'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
    width: 29,
    height: 29,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}
