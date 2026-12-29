import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/journal.dart';
import 'recorder.dart';

class _Photo extends StatelessWidget {
  const _Photo(this.item, {this.full = false});
  final MediaItem item;
  final bool full;

  @override
  Widget build(BuildContext context) {
    return Image.file(
      item.file,
      fit: full ? BoxFit.contain : BoxFit.cover,
      cacheWidth: full ? 2400 : 600,
      errorBuilder: (_, _, _) => const ColoredBox(
        color: Color(0xff363634),
        child: Center(
          child: Icon(Icons.broken_image_outlined, semanticLabel: '无法读取照片'),
        ),
      ),
    );
  }
}

class MediaPreview extends StatelessWidget {
  const MediaPreview(this.items, {super.key});
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context) {
    final photos = items.where((m) => !m.audio).toList();
    final audio = items.where((m) => m.audio).toList();
    final total = audio.fold<int>(0, (sum, m) => sum + (m.durationMs ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (photos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: photos.length == 1
                    ? 1.72
                    : photos.length == 2
                    ? 2
                    : 3,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < photos.length && i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _Photo(photos[i]),
                            if (i == 2 && photos.length > 3)
                              ColoredBox(
                                color: Colors.black45,
                                child: Center(
                                  child: Text(
                                    '+${photos.length - 3}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        if (audio.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Icon(
                  Icons.graphic_eq,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${audio.length} 段录音 · ${durationText(Duration(milliseconds: total))}',
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class MediaContent extends StatefulWidget {
  const MediaContent(this.items, {required this.header, super.key});
  final List<MediaItem> items;
  final Widget header;

  @override
  State<MediaContent> createState() => _MediaContentState();
}

class _MediaContentState extends State<MediaContent>
    with WidgetsBindingObserver {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _state;
  StreamSubscription<PlayerException>? _errors;
  String? _current;
  bool _loading = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _player?.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state?.cancel();
    _errors?.cancel();
    _player?.dispose();
    super.dispose();
  }

  void _failed(Object _) {
    if (mounted) setState(() => _error = true);
  }

  Future<void> _toggle(MediaItem item) async {
    if (_loading) return;
    try {
      if (_player == null) {
        final player = _player = AudioPlayer();
        _state = player.playerStateStream.listen((_) {
          if (mounted) setState(() {});
        });
        _errors = player.errorStream.listen(_failed);
      }
      final player = _player!;
      if (_current != item.id || _error) {
        setState(() {
          _current = item.id;
          _error = false;
          _loading = true;
        });
        await player.pause();
        await player.setFilePath(item.file.path);
      } else if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      } else if (player.playing) {
        await player.pause();
        return;
      }
      if (mounted) unawaited(player.play().catchError(_failed));
    } catch (error) {
      _failed(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _audio(MediaItem item) {
    final player = _current == item.id ? _player : null;
    final playing =
        player != null &&
        player.playing &&
        player.processingState != ProcessingState.completed;
    final duration =
        player?.duration ?? Duration(milliseconds: item.durationMs ?? 0);
    return Material(
      borderRadius: BorderRadius.circular(16),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Row(
        children: [
          IconButton(
            onPressed: () => _toggle(item),
            tooltip: playing ? '暂停录音播放' : '播放录音',
            icon: player != null && _loading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
          ),
          Expanded(
            child: player != null && _error
                ? const Text('无法播放，请检查录音文件')
                : StreamBuilder<Duration>(
                    key: ValueKey(item.id),
                    stream: player?.positionStream,
                    builder: (context, snapshot) {
                      final pos = snapshot.data ?? Duration.zero;
                      return Row(
                        children: [
                          Expanded(
                            child: Slider(
                              max: duration.inMilliseconds
                                  .clamp(1, double.infinity)
                                  .toDouble(),
                              value: pos.inMilliseconds
                                  .clamp(0, duration.inMilliseconds)
                                  .toDouble(),
                              onChanged: player == null || _loading
                                  ? null
                                  : (value) => player.seek(
                                      Duration(milliseconds: value.round()),
                                    ),
                            ),
                          ),
                          Text(durationText(playing ? pos : duration)),
                        ],
                      );
                    },
                  ),
          ),
          const SizedBox(width: 14),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.items.where((m) => !m.audio).toList();
    return ListView.builder(
      shrinkWrap: true,
      itemCount: widget.items.length + 1,
      itemBuilder: (_, index) {
        if (index == 0) return widget.header;
        final item = widget.items[index - 1];
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: item.audio
              ? _audio(item)
              : InkWell(
                  onTap: () {
                    _player?.pause();
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => _Gallery(photos, photos.indexOf(item)),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(aspectRatio: 1.6, child: _Photo(item)),
                  ),
                ),
        );
      },
    );
  }
}

class _Gallery extends StatefulWidget {
  const _Gallery(this.photos, this.index);
  final List<MediaItem> photos;
  final int index;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  late int _index = widget.index;
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      title: Text('${_index + 1} / ${widget.photos.length}'),
    ),
    body: PageView.builder(
      controller: _pages,
      itemCount: widget.photos.length,
      onPageChanged: (i) => setState(() => _index = i),
      itemBuilder: (_, i) => InteractiveViewer(
        maxScale: 5,
        child: Center(child: _Photo(widget.photos[i], full: true)),
      ),
    ),
  );
}
