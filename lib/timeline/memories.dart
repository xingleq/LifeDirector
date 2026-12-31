import 'dart:math';
import 'package:flutter/material.dart';
import '../data/journal.dart';
import 'editor.dart';
import 'media_widgets.dart';
import 'timeline_widgets.dart';

class Memories extends StatelessWidget {
  const Memories({
    super.key,
    required this.window,
    required this.onSelect,
    required this.onOpen,
  });
  final FilmWindow window;
  final ValueChanged<int> onSelect;
  final ValueChanged<Entry> onOpen;

  Widget _cover(BuildContext context, Entry e, {bool full = false}) {
    final m = e.media.where((m) => !m.audio).firstOrNull;
    if (m != null) return Cover(m, width: full ? 1080 : 180);
    final night = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: night ? const Color(0xff242137) : const Color(0xff773e42),
        ),
        FittedBox(
          alignment: Alignment(
            .17 + .26 * (e.note.occurredAt.hashCode % 4) / 3,
            0,
          ),
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: 320,
            height: 160,
            child: CustomPaint(
              painter: Dusk(night, seed: e.note.occurredAt.hashCode),
            ),
          ),
        ),
        Align(
          alignment: const Alignment(0, -.53),
          child: Icon(
            e.media.isEmpty
                ? Icons.format_quote_rounded
                : Icons.graphic_eq_rounded,
            size: full ? 64 : 21,
            color: Colors.white70,
          ),
        ),
      ],
    );
  }

  String _kind(Entry e) {
    final photos = e.media.where((i) => i.photo).length;
    final videos = e.media.where((i) => i.video).length;
    final audio = e.media.length - photos - videos;
    return e.media.isEmpty
        ? '文字'
        : [
            if (photos > 0) '$photos 张照片',
            if (videos > 0) '$videos 段视频',
            if (audio > 0) '$audio 段录音',
          ].join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    if (window.total == 0) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.movie_filter_outlined,
              size: 46,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            const Text('写下第一条手记，就能在这里回看'),
          ],
        ),
      );
    }
    final page = window.index;
    final e = window.frames[page - window.start];
    final n = e.note;
    final d = n.wallTime;
    final theme = Theme.of(context);
    final accent = theme.brightness == Brightness.dark
        ? const Color(0xffe3d3ff)
        : const Color(0xffffdfbd);
    void move(int step) => onSelect((page + step) % window.total);
    void open() => onOpen(e);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        if (speed.abs() > 60 && window.total > 1) move(speed < 0 ? 1 : -1);
      },
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  layoutBuilder: (current, older) => Stack(
                    fit: StackFit.expand,
                    children: [...older, ?current],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(e.id),
                    child: _cover(context, e, full: true),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xb5161124),
                        Color(0x00161124),
                        Color(0x16161124),
                        Color(0xbf141120),
                        Color(0xf5120f1c),
                      ],
                      stops: [0, .26, .39, .73, 1],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 52,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '回忆放映厅　${page + 1} / ${window.total}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  letterSpacing: .5,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (window.total > 1)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () => move(
                                  1 + Random().nextInt(window.total - 1),
                                ),
                                icon: const Icon(
                                  Icons.shuffle_rounded,
                                  size: 17,
                                ),
                                label: const Text('随机回忆'),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) => SingleChildScrollView(
                            key: ValueKey(e.id),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: box.maxHeight,
                                minWidth: box.maxWidth,
                              ),
                              child: GestureDetector(
                                onTap: open,
                                behavior: HitTestBehavior.opaque,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${dateText(d)}   ${clockText(d)}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: accent,
                                        letterSpacing: .8,
                                        shadows: const [Shadow(blurRadius: 5)],
                                      ),
                                    ),
                                    if (n.title.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        n.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.headlineSmall
                                            ?.copyWith(
                                              fontSize: 26,
                                              color: Colors.white,
                                              shadows: const [
                                                Shadow(blurRadius: 7),
                                              ],
                                            ),
                                      ),
                                    ],
                                    if (n.body.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        n.body,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          height: 1.65,
                                          fontSize: 15,
                                          color: Colors.white,
                                          shadows: [Shadow(blurRadius: 6)],
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Text(
                                      [
                                        _kind(e),
                                        if (e.labels.isNotEmpty) e.labels,
                                      ].join('　'),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: open,
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.zero,
                                ),
                                label: const Text('查看记录'),
                                icon: const Icon(Icons.arrow_forward, size: 17),
                                iconAlignment: IconAlignment.end,
                              ),
                            ),
                          ),
                          if (window.total > 1) ...[
                            IconButton(
                              onPressed: () => move(-1),
                              tooltip: '上一段回忆',
                              color: Colors.white,
                              icon: const Icon(Icons.chevron_left),
                            ),
                            IconButton(
                              onPressed: () => move(1),
                              tooltip: '下一段回忆',
                              color: Colors.white,
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (window.total > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SizedBox(
                height: 68,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final (i, frame) in window.frames.indexed)
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 86),
                          child: _thumbnail(context, frame, window.start + i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _thumbnail(BuildContext context, Entry frame, int index) {
    final selected = index == window.index;
    final date = frame.note.wallTime;
    final primary = Theme.of(context).colorScheme.primary;
    void select() => onSelect(index);
    return Semantics(
      selected: selected,
      label: '第 ${index + 1} 段回忆，${dateText(date)}',
      button: true,
      onTap: select,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: select,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _cover(context, frame),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.center,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${date.month}/${date.day}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MemoryCenter extends StatelessWidget {
  const MemoryCenter({
    super.key,
    required this.child,
    required this.favorite,
    required this.firsts,
    required this.sounds,
    required this.today,
  });
  final Widget child;
  final VoidCallback favorite, firsts, sounds, today;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), c = theme.colorScheme;
    final actions = [
      (Icons.favorite_border_rounded, '珍藏回忆', favorite),
      (Icons.graphic_eq_rounded, '声音记忆', sounds),
      (Icons.spa_outlined, '人生第一次', firsts),
      (Icons.history_rounded, '那年今日', today),
    ];
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final font = MediaQuery.textScalerOf(context).scale(12);
          final cols = box.maxWidth / 4 >= font * 5.5 + 10 ? 4 : 2;
          final rowHeight = 55 + font * 1.6;
          final available = box.maxHeight - rowHeight * (4 ~/ cols) - 8;
          final height = max(388.0, available);
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              SizedBox(height: height, child: child),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Wrap(
                  children: [
                    for (final a in actions)
                      SizedBox(
                        width: (box.maxWidth - 16) / cols,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: a.$3,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: rowHeight),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(a.$1, color: c.primary, size: 22),
                                const SizedBox(height: 6),
                                Text(
                                  a.$2,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: c.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
