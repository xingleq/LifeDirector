import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import '../data/journal.dart';
import 'editor.dart';
import 'media_widgets.dart';
import 'recorder.dart';

String _title(Sound s) => s.media.audioTitle.isNotEmpty
    ? s.media.audioTitle
    : s.note.title.isNotEmpty
    ? s.note.title
    : '${dateText(s.note.wallTime)}的声音';

class SoundsPage extends StatefulWidget {
  const SoundsPage(this.repo, {super.key});
  final EntryRepository repo;
  @override
  State<SoundsPage> createState() => _SoundsPageState();
}

class _SoundsPageState extends State<SoundsPage> {
  late Future<List<Sound>> future = widget.repo.sounds();
  String? category;
  bool favorites = false;
  Future<void> edit(Sound s, {bool toggle = false}) async {
    final m = s.media;
    var title = m.audioTitle, group = m.audioCategory;
    if (!toggle) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('整理这段声音'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: title,
                  maxLength: 64,
                  onChanged: (v) => title = v,
                  decoration: const InputDecoration(labelText: '录音名称'),
                ),
                TextFormField(
                  initialValue: group,
                  maxLength: 32,
                  onChanged: (v) => group = v,
                  decoration: const InputDecoration(
                    labelText: '分类',
                    hintText: '家人、自然、我的独白…',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    try {
      await widget.repo.renameSound(
        m.id,
        title: title,
        category: group,
        favorite: toggle ? !m.audioFavorite : m.audioFavorite,
      );
      if (mounted) {
        setState(() {
          if (!toggle) category = null;
          future = widget.repo.sounds();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('录音信息未保存')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('声音记忆馆')),
    body: FutureBuilder(
      future: future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => future = widget.repo.sounds()),
              child: const Text('读取录音失败，点此重试'),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = snap.requireData;
        final list = all
            .where(
              (s) =>
                  (!favorites || s.media.audioFavorite) &&
                  (category == null || s.media.audioCategory == category),
            )
            .toList();
        final groups = all
            .map((s) => s.media.audioCategory)
            .where((s) => s.isNotEmpty)
            .toSet();
        final total = Duration(
          milliseconds: all.fold<int>(
            0,
            (n, s) => n + (s.media.durationMs ?? 0),
          ),
        );
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: list.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '有些瞬间，闭上眼睛才能看见。',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text('${all.length} 段声音  ·  ${durationText(total)}'),
                  Wrap(
                    spacing: 7,
                    children: [
                      ChoiceChip(
                        label: const Text('全部'),
                        selected: !favorites && category == null,
                        onSelected: (_) => setState(() {
                          favorites = false;
                          category = null;
                        }),
                      ),
                      FilterChip(
                        label: const Text('珍藏'),
                        selected: favorites,
                        onSelected: (v) => setState(() => favorites = v),
                      ),
                      for (final g in groups)
                        ChoiceChip(
                          label: Text(g),
                          selected: g == category,
                          onSelected: (on) =>
                              setState(() => category = on ? g : null),
                        ),
                    ],
                  ),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Text(
                        all.isEmpty ? '在「记录」中录一段声音，或给旧手记追加录音。' : '这里还没有录音',
                      ),
                    ),
                ],
              );
            }
            final s = list[i - 1], m = s.media;
            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: SizedBox.square(
                  dimension: 46,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (s.cover != null) Cover(s.cover!, width: 160),
                        ColoredBox(
                          color: s.cover == null
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Colors.black38,
                        ),
                        Icon(
                          Icons.play_arrow_rounded,
                          color: s.cover == null
                              ? Theme.of(context).colorScheme.primary
                              : Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),
                title: Text(
                  _title(s),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${dateText(s.note.wallTime)} · ${durationText(Duration(milliseconds: m.durationMs ?? 0))}${m.audioCategory.isEmpty ? '' : '\n${m.audioCategory}'}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '珍藏录音',
                      onPressed: () => edit(s, toggle: true),
                      icon: Icon(
                        m.audioFavorite
                            ? Icons.favorite
                            : Icons.favorite_border,
                      ),
                    ),
                    IconButton(
                      tooltip: '整理录音',
                      onPressed: () => edit(s),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
                onTap: () async {
                  final id = await Navigator.push<String>(
                    context,
                    MaterialPageRoute(builder: (_) => _Listen(list, i - 1)),
                  );
                  if (context.mounted && id != null) Navigator.pop(context, id);
                },
              ),
            );
          },
        );
      },
    ),
  );
}

class _Listen extends StatefulWidget {
  const _Listen(this.items, this.start);
  final List<Sound> items;
  final int start;
  @override
  State<_Listen> createState() => _ListenState();
}

class _ListenState extends State<_Listen> with WidgetsBindingObserver {
  final player = AudioPlayer();
  late int index = widget.start;
  Sound get current => widget.items[index];
  bool busy = false,
      failed = false,
      loop = false,
      continuous = false,
      active = true;
  late final StreamSubscription<ProcessingState> subscription;
  List<int> wave = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    subscription = player.processingStateStream.listen((s) {
      if (!mounted || busy || s != ProcessingState.completed || !active) return;
      if (continuous && !loop && index + 1 < widget.items.length) {
        load(index + 1);
      } else {
        player.pause();
      }
    });
    load(index);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (!active) player.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    subscription.cancel();
    player.dispose();
    super.dispose();
  }

  Future<void> peaks(int i, String path) async {
    try {
      final data = await const MethodChannel(
        'app.lifedirector.journal/waveform',
      ).invokeListMethod<int>('peaks', path);
      if (mounted && i == index && data != null) setState(() => wave = data);
    } catch (_) {
      /* Seeking remains available for unsupported codecs. */
    }
  }

  Future<void> play() async {
    try {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      if (active && mounted) await player.play();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> load(int i) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
      index = i;
      wave = [];
    });
    final path = current.media.file.path;
    peaks(i, path);
    try {
      await player.pause();
      await player.setFilePath(path);
      if (mounted) play();
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), c = theme.colorScheme;
    final s = current;
    final ms = max(
      1,
      player.duration?.inMilliseconds ?? s.media.durationMs ?? 1,
    );
    final peak = wave.fold<int>(1, max);
    return Scaffold(
      appBar: AppBar(title: Text('${index + 1} / ${widget.items.length}')),
      body: ListView(
        padding: const EdgeInsets.all(23),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(
              aspectRatio: 1.48,
              child: s.cover != null
                  ? Cover(s.cover!)
                  : ColoredBox(
                      color: c.primaryContainer,
                      child: Icon(
                        Icons.graphic_eq_rounded,
                        size: 100,
                        color: c.primary,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 22),
          Text(_title(s), style: theme.textTheme.headlineSmall),
          Text(dateText(s.note.wallTime)),
          const SizedBox(height: 20),
          if (failed)
            TextButton(
              onPressed: () => load(index),
              child: const Text('无法播放，点此重试'),
            ),
          StreamBuilder(
            stream: player.positionStream,
            builder: (context, snap) {
              final pos = (snap.data ?? Duration.zero).inMilliseconds.clamp(
                0,
                ms,
              );
              return Column(
                children: [
                  SizedBox(
                    height: 62,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        for (final (i, n) in wave.indexed)
                          Expanded(
                            child: FractionallySizedBox(
                              widthFactor: .6,
                              child: Container(
                                height: 3 + 57 * sqrt(n / peak),
                                decoration: BoxDecoration(
                                  color: i * ms <= pos * wave.length
                                      ? c.primary
                                      : c.outline,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Slider(
                    max: ms.toDouble(),
                    value: pos.toDouble(),
                    onChanged: busy
                        ? null
                        : (v) => player.seek(Duration(milliseconds: v.round())),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(durationText(Duration(milliseconds: pos))),
                      Text(durationText(Duration(milliseconds: ms))),
                    ],
                  ),
                ],
              );
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: '上一段',
                onPressed: busy || index == 0 ? null : () => load(index - 1),
                icon: const Icon(Icons.skip_previous),
              ),
              StreamBuilder(
                stream: player.playingStream,
                builder: (context, snap) => IconButton.filled(
                  tooltip: player.playing ? '暂停' : '播放',
                  iconSize: 36,
                  onPressed: busy
                      ? null
                      : () => player.playing ? player.pause() : play(),
                  icon: Icon(player.playing ? Icons.pause : Icons.play_arrow),
                ),
              ),
              IconButton(
                tooltip: '下一段',
                onPressed: busy || index + 1 == widget.items.length
                    ? null
                    : () => load(index + 1),
                icon: const Icon(Icons.skip_next),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              FilterChip(
                label: const Text('单曲循环'),
                selected: loop,
                onSelected: (v) {
                  player.setLoopMode(v ? LoopMode.one : LoopMode.off);
                  setState(() {
                    loop = v;
                    continuous = false;
                  });
                },
              ),
              FilterChip(
                label: const Text('连续播放'),
                selected: continuous,
                onSelected: (v) {
                  player.setLoopMode(LoopMode.off);
                  setState(() {
                    continuous = v;
                    loop = false;
                  });
                },
              ),
            ],
          ),
          if (s.note.body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(s.note.body),
            ),
          TextButton(
            onPressed: () {
              player.pause();
              Navigator.pop(context, s.entryId);
            },
            child: const Text('查看那天的手记'),
          ),
        ],
      ),
    );
  }
}
