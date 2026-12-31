import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/journal.dart';
import 'editor.dart';
import 'moods.dart';
import 'media_widgets.dart';
import 'recorder.dart';
import '../style.dart';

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
    final time = entry.note.wallTime;
    final today = JournalDay.of(context);
    final label = DateUtils.isSameDay(today, time)
        ? '今天'
        : DateUtils.isSameDay(time, DateUtils.addDaysToDate(today, -1))
        ? '昨天'
        : '星期${'一二三四五六日'[time.weekday - 1]}';
    final media = entry.media;
    final images = media.where((m) => !m.audio).toList();
    final voice = media.where((m) => m.audio).toList();
    final videos = images.where((m) => m.video).toList();
    final photos = images.length - videos.length;
    final note = entry.note;
    String summary(List<MediaItem> items, String kind) {
      final ms = items.fold<int>(0, (n, m) => n + (m.durationMs ?? 0));
      return '${items.length} 段$kind · ${durationText(Duration(milliseconds: ms))}';
    }

    final visualSummary = [
      if (photos > 0) '$photos 张照片',
      if (videos.isNotEmpty) summary(videos, '视频'),
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (images.isNotEmpty) ...[
                const SizedBox(height: 10),
                _PhotoLayout(images),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 9,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (showDate)
                    Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  if (showDate && !DateUtils.isSameDay(today, time))
                    Text(dateText(time), style: theme.textTheme.bodySmall),
                  Text(
                    clockText(time),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (visualSummary.isNotEmpty)
                    Text(visualSummary, style: theme.textTheme.bodySmall),
                  for (final mood in entry.traits.moods)
                    MoodIcon(mood, size: 22),
                  if (entry.favorite)
                    Icon(
                      Icons.favorite_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                  if (entry.firstTime)
                    Icon(Icons.spa_outlined, size: 17, color: colors.primary),
                  if (entry.hasDraft)
                    Text('有草稿', style: theme.textTheme.labelSmall),
                ],
              ),
              if (note.title.isNotEmpty) ...[
                const SizedBox(height: 7),
                Text(
                  note.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge,
                ),
              ],
              if (note.body.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  note.body,
                  maxLines: images.isEmpty ? 5 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 15,
                    height: 1.65,
                  ),
                ),
              ],
              if (voice.isNotEmpty || entry.labels.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      if (voice.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 15,
                              backgroundColor: colors.primaryContainer,
                              foregroundColor: colors.primary,
                              child: const Icon(
                                Icons.mic_none_rounded,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Icon(
                              Icons.graphic_eq_rounded,
                              color: colors.primary,
                              size: 19,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                summary(voice, '录音'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (entry.labels.isNotEmpty)
                        Text(
                          entry.labels,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 17),
              const Divider(height: 1),
            ],
          ),
        ),
      ),
    );
  }
}

// Only decode the three visible previews. The full set stays in the detail view.
class _PhotoLayout extends StatelessWidget {
  const _PhotoLayout(this.items);
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context) {
    Widget frame(int index) => Stack(
      fit: StackFit.expand,
      children: [
        Cover(items[index], width: index == 0 ? 900 : 420),
        if (index == 2 && items.length > 3)
          ColoredBox(
            color: Colors.black45,
            child: Center(
              child: Text(
                '+${items.length - 3}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          )
        else if (items[index].video)
          const Center(
            child: Icon(
              Icons.play_circle_outline,
              size: 34,
              color: Colors.white,
              shadows: [Shadow(blurRadius: 10)],
            ),
          ),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: items.length == 1 ? 1.72 : 1.85,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: items.length > 2 ? 2 : 1, child: frame(0)),
            if (items.length > 1) ...[
              const SizedBox(width: 3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: frame(1)),
                    if (items.length > 2) ...[
                      const SizedBox(height: 3),
                      Expanded(child: frame(2)),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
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
      padding: const EdgeInsets.fromLTRB(26, 12, 26, 24),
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
              child: AspectRatio(
                aspectRatio: 2,
                child: CustomPaint(
                  painter: Dusk(theme.brightness == Brightness.dark),
                ),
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
class Dusk extends CustomPainter {
  const Dusk(this.night, {this.seed = 18});
  final int seed;
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320, size.height / 160);
    const sky = Rect.fromLTWH(0, 0, 320, 160);
    final paint = Paint();
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(sky, const Radius.circular(20)));
    canvas.drawRect(
      sky,
      paint
        ..shader = RadialGradient(
          center: Alignment(.24, .04),
          radius: .74,
          colors: night
              ? const [
                  Color(0xffdd9579),
                  Color(0xff76528c),
                  Color(0xff453361),
                  Color(0xff25243f),
                ]
              : const [
                  Color(0xffffd398),
                  Color(0xfffaac79),
                  Color(0xffce7762),
                  Color(0xff965465),
                ],
        ).createShader(sky),
    );
    paint.shader = null;
    canvas.drawCircle(
      const Offset(199, 76),
      24,
      paint..color = const Color(0xffffda99),
    );
    final random = math.Random(seed);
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

    ridge(night ? const Color(0xff685077) : const Color(0xffad5b44), const [
      Offset(0, 64),
      Offset(72, 82),
      Offset(119, 61),
      Offset(152, 75),
      Offset(169, 72),
      Offset(206, 97),
      Offset(265, 62),
      Offset(320, 77),
    ]);
    ridge(night ? const Color(0xff44385d) : const Color(0xff8c473f), const [
      Offset(0, 76),
      Offset(85, 98),
      Offset(121, 88),
      Offset(181, 111),
      Offset(226, 96),
      Offset(257, 90),
      Offset(320, 58),
    ]);
    ridge(night ? const Color(0xff312947) : const Color(0xff663b39), const [
      Offset(0, 62),
      Offset(42, 81),
      Offset(75, 97),
      Offset(112, 101),
      Offset(201, 128),
      Offset(247, 114),
      Offset(320, 97),
    ]);
    ridge(night ? const Color(0xff201e37) : const Color(0xff462e36), const [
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
  bool shouldRepaint(Dusk oldDelegate) =>
      oldDelegate.night != night || oldDelegate.seed != seed;
}
