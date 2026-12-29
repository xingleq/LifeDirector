import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/journal.dart';
import 'editor.dart';
import 'media_widgets.dart';

class TimelineCard extends StatelessWidget {
  const TimelineCard({
    super.key,
    required this.entry,
    required this.showDate,
    required this.onTap,
  });
  final Entry entry;
  final bool showDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final note = entry.note;
    final time = note.wallTime;
    final today = DateTime.now();
    final label = DateUtils.isSameDay(time, today)
        ? '今天'
        : DateUtils.isSameDay(time, DateUtils.addDaysToDate(today, -1))
        ? '昨天'
        : const ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'][time.weekday -
              1];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showDate)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 14),
              child: Row(
                children: [
                  Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      dateText(time),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 14,
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      VerticalDivider(width: 1, color: colors.outlineVariant),
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: Icon(
                          Icons.circle,
                          size: 9,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Material(
                      color: const Color(0xff212421),
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: onTap,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    clockText(time),
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: colors.primary,
                                        ),
                                  ),
                                  const Spacer(),
                                  if (entry.hasDraft)
                                    Text(
                                      '有草稿',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    entry.media.isEmpty
                                        ? Icons.notes_rounded
                                        : entry.media.any((m) => !m.audio)
                                        ? Icons.photo_outlined
                                        : Icons.mic_none,
                                    color: colors.outline,
                                    size: 17,
                                  ),
                                ],
                              ),
                              if (entry.media.isNotEmpty)
                                MediaPreview(entry.media),
                              if (note.title.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    note.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (note.body.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    note.body,
                                    maxLines: 5,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      height: 1.6,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyTimeline extends StatelessWidget {
  const EmptyTimeline({
    super.key,
    required this.trash,
    required this.searching,
  });
  final bool trash;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 12, 26, 104),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (trash || searching)
            Icon(
              trash ? Icons.delete_outline : Icons.search_off,
              size: 44,
              color: theme.colorScheme.primary,
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: const AspectRatio(
                aspectRatio: 2,
                child: CustomPaint(painter: _Dusk()),
              ),
            ),
          const SizedBox(height: 26),
          Text(
            trash
                ? '回收站是空的'
                : searching
                ? '没有匹配的记录'
                : '还没有记录',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          Text(
            trash
                ? '移到这里的记录可以恢复。'
                : searching
                ? '换个关键词试试。'
                : '从今天想记住的一件小事开始。',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (!trash && !searching)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Text(
                '仅保存在本机，卸载应用会清除记录',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// A quiet landscape in the viewfinder, drawn without any network assets.
class _Dusk extends CustomPainter {
  const _Dusk();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320);
    const sky = Rect.fromLTWH(0, 0, 320, 160);
    final paint = Paint();
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(sky, const Radius.circular(20)));
    canvas.drawRect(
      sky,
      paint
        ..shader = const RadialGradient(
          center: Alignment(.24, .04),
          radius: .74,
          colors: [
            Color(0xffc48f5c),
            Color(0xff624e41),
            Color(0xff303637),
            Color(0xff202727),
          ],
        ).createShader(sky),
    );
    paint.shader = null;
    canvas.drawCircle(
      const Offset(199, 76),
      24,
      paint..color = const Color(0xffffda99),
    );
    final random = math.Random(18);
    for (var i = 0; i < 42; i++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * 320, random.nextDouble() * 62),
        random.nextDouble() * .85,
        paint..color = const Color(0x99fff1d6),
      );
    }
    void ridge(Color color, List<Offset> points) {
      canvas.drawPath(
        Path()..addPolygon([
          const Offset(0, 160),
          ...points,
          const Offset(320, 160),
        ], true),
        paint..color = color,
      );
    }

    ridge(const Color(0xff665142), const [
      Offset(0, 64),
      Offset(72, 82),
      Offset(119, 61),
      Offset(152, 75),
      Offset(169, 72),
      Offset(206, 97),
      Offset(265, 62),
      Offset(320, 77),
    ]);
    ridge(const Color(0xff3a3832), const [
      Offset(0, 76),
      Offset(85, 98),
      Offset(121, 88),
      Offset(181, 111),
      Offset(226, 96),
      Offset(257, 90),
      Offset(320, 58),
    ]);
    ridge(const Color(0xff222b29), const [
      Offset(0, 62),
      Offset(42, 81),
      Offset(75, 97),
      Offset(112, 101),
      Offset(201, 128),
      Offset(247, 114),
      Offset(320, 97),
    ]);
    ridge(const Color(0xff19201f), const [
      Offset(0, 104),
      Offset(59, 124),
      Offset(152, 141),
      Offset(233, 131),
      Offset(320, 104),
    ]);
    for (final x in [14.0, 306.0]) {
      for (final y in [14.0, 146.0]) {
        final origin = Offset(x, y);
        paint
          ..color = const Color(0xaaffebca)
          ..strokeWidth = 1.2;
        canvas.drawLine(origin, origin + Offset(x < 160 ? 14 : -14, 0), paint);
        canvas.drawLine(origin, origin + Offset(0, y < 80 ? 14 : -14), paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Dusk oldDelegate) => false;
}
