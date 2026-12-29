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
    final accent = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xffd8c2ff)
        : const Color(0xffffcb9e);
    void move(int step) => onSelect((page + step) % window.total);
    void open() => onOpen(e);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        if (speed.abs() > 60 && window.total > 1) move(speed < 0 ? 1 : -1);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            layoutBuilder: (current, older) =>
                Stack(fit: StackFit.expand, children: [...older, ?current]),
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
                  Color(0xbc15101f),
                  Color(0x101d162b),
                  Color(0xca171426),
                  Color(0xff14111e),
                ],
                stops: [0, .3, .7, 1],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '回忆放映厅  ·  ${page + 1} / ${window.total}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            letterSpacing: .7,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (window.total > 1)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () =>
                              move(1 + Random().nextInt(window.total - 1)),
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: const Text('随机回忆'),
                        ),
                    ],
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        key: ValueKey(e.id),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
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
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: .8,
                                  ),
                                ),
                                if (n.title.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 9),
                                    child: Text(
                                      n.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                if (n.body.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Text(
                                      n.body,
                                      maxLines: 4,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        height: 1.65,
                                        fontSize: 15,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                Text(
                                  [
                                    _kind(e),
                                    if (e.labels.isNotEmpty) e.labels,
                                  ].join('　'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: accent, fontSize: 13),
                                ),
                                const SizedBox(height: 8),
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
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 70,
                    child: Row(
                      children: [
                        for (var i = 0; i < window.frames.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: Semantics(
                                button: true,
                                selected: page == window.start + i,
                                label: '第 ${window.start + i + 1} 条记录',
                                child: GestureDetector(
                                  onTap: () => onSelect(window.start + i),
                                  child: Container(
                                    foregroundDecoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      border: page == window.start + i
                                          ? Border.all(
                                              color: accent,
                                              width: 2.5,
                                            )
                                          : null,
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        _cover(context, window.frames[i]),
                                        ColoredBox(
                                          color: page == window.start + i
                                              ? Colors.black12
                                              : Colors.black38,
                                        ),
                                        Positioned(
                                          bottom: 6,
                                          left: 7,
                                          right: 7,
                                          child: FittedBox(
                                            alignment: Alignment.centerLeft,
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              '${window.frames[i].note.wallTime.month}/${window.frames[i].note.wallTime.day}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.white,
                                                fontWeight: FontWeight.w600,
                                              ),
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
                        for (int i = window.frames.length; i < 5; i++)
                          const Spacer(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 17),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
