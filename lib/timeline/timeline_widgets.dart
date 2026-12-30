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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          if (showDate)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 13),
              child: Row(
                children: [
                  Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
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
          Stack(
            children: [
              Positioned(
                left: 4,
                top: 10,
                bottom: 0,
                child: ColoredBox(
                  color: colors.outlineVariant,
                  child: const SizedBox(width: 1),
                ),
              ),
              Positioned(
                left: 0,
                top: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 9),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 18, bottom: 17),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          clockText(time),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            entry.labels,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ),
                        for (final mood in entry.traits.moods)
                          MoodIcon(mood, size: 23),
                        if (entry.favorite)
                          Icon(
                            Icons.favorite_rounded,
                            size: 17,
                            color: colors.primary,
                          ),
                        if (entry.firstTime)
                          Icon(
                            Icons.spa_outlined,
                            size: 17,
                            color: colors.primary,
                          ),
                        if (entry.hasDraft)
                          Text('有草稿', style: theme.textTheme.labelSmall),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Material(
                      borderRadius: BorderRadius.circular(18),
                      color:
                          entry.media.isNotEmpty &&
                              entry.media.every((m) => m.audio)
                          ? colors.primaryContainer
                          : colors.surfaceContainerLow,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(onTap: onTap, child: _Story(entry)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Story extends StatelessWidget {
  const _Story(this.entry);
  final Entry entry;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visuals = entry.media.where((m) => !m.audio);
    final image = visuals.firstOrNull;
    final note = entry.note;
    final voice = entry.media.where((m) => m.audio);
    final video = entry.media.where((m) => m.video);
    String summary(Iterable<MediaItem> items, String kind) {
      final ms = items.fold<int>(0, (n, m) => n + (m.durationMs ?? 0));
      return '${items.length} 段$kind · ${durationText(Duration(milliseconds: ms))}';
    }

    Widget copy(bool overlay) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (note.title.isNotEmpty)
          Text(
            note.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: overlay ? Colors.white : colors.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (note.body.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: note.title.isEmpty ? 0 : 5),
            child: Text(
              note.body,
              maxLines: overlay ? 2 : 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: overlay ? 13 : 15,
                height: 1.5,
                color: overlay ? Colors.white : colors.onSurface,
              ),
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (image != null)
          Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: const Color(0xff352d42),
                  child: Cover(image, width: 900),
                ),
              ),
              if (!note.isEmpty)
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Color(0x85160e1c),
                          Color(0xe0000000),
                        ],
                      ),
                    ),
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 168),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                image.video
                                    ? Icons.play_circle_outline
                                    : Icons.photo_outlined,
                                size: 16,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  [
                                    if (visuals.length > video.length)
                                      '${visuals.length - video.length} 张照片',
                                    if (video.isNotEmpty) summary(video, '视频'),
                                  ].join('  ·  '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!note.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 35),
                          child: copy(true),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          )
        else if (!note.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, voice.isEmpty ? 16 : 0),
            child: copy(false),
          ),
        if (voice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 15),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  child: const Icon(Icons.mic_none_rounded, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    summary(voice, '录音'),
                    style: TextStyle(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(Icons.graphic_eq, color: colors.primary),
              ],
            ),
          ),
      ],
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
