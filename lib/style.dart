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
  final bg = night ? const Color(0xff1b192b) : const Color(0xfffff4e8);
  final paper = night ? const Color(0xff242137) : const Color(0xfffffaf4);
  final accent = night ? const Color(0xffc3a6ff) : const Color(0xffb54322);
  final ink = night ? const Color(0xfff6f1ff) : const Color(0xff492b22);
  final wash = night ? const Color(0xff352d51) : const Color(0xffffe3cf);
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
    onSurfaceVariant: night ? const Color(0xffc9bddf) : const Color(0xff805544),
    outlineVariant: night ? const Color(0xff493f62) : const Color(0xffefd7c5),
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: paper),
    dividerColor: scheme.outlineVariant,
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
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(29),
    painter: _Path(Theme.of(context).brightness == Brightness.dark),
  );
}

class _Path extends CustomPainter {
  const _Path(this.night);
  final bool night;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 100);
    final box = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 100, 100),
      const Radius.circular(27),
    );
    c.clipRRect(box);
    final p = Paint()
      ..color = night ? const Color(0xff674d94) : const Color(0xffac4025);
    c.drawRRect(box, p);
    c.drawCircle(
      const Offset(69, 27.5),
      13.5,
      p..color = night ? const Color(0xffff995c) : const Color(0xffffcd88),
    );
    c.drawPath(
      Path()
        ..moveTo(-10, 115)
        ..cubicTo(-3, 80, 16, 71, 44, 69)
        ..cubicTo(82, 65, 82, 56, 58, 53)
        ..cubicTo(28, 50, 29, 35, 69, 35)
        ..cubicTo(38, 38, 36, 46, 60, 48)
        ..cubicTo(91, 51, 91, 72, 46, 76)
        ..cubicTo(24, 78, 16, 91, 16, 115)
        ..close(),
      p..color = const Color(0xfffff5de),
    );
    c.drawCircle(const Offset(61, 50.5), 5, p);
    c.drawCircle(const Offset(38, 73), 7.5, p);
  }

  @override
  bool shouldRepaint(_Path old) => night != old.night;
}
