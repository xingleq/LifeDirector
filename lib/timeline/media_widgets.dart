import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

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

// UUID paths are immutable. Keep compressed frames in memory only and
// coalesce repeated requests for the same thumbnail across calendar views.
class VideoFrames {
  static final _cache = <String, Future<Uint8List?>>{};
  static void clear() => _cache.clear();
  static Future<Uint8List?> get(String path) {
    final existing = _cache.remove(path);
    if (existing != null) return _cache[path] = existing;
    if (_cache.length >= 32) _cache.remove(_cache.keys.first);
    final frame = _read(path);
    _cache[path] = frame;
    frame.then((bytes) {
      if ((bytes == null || bytes.length > 512 * 1024) &&
          identical(frame, _cache[path])) {
        _cache.remove(path);
      }
    });
    return frame;
  }

  static Future<Uint8List?> _read(String path) async {
    try {
      return await const MethodChannel(
        'app.lifedirector.mobile/storage',
      ).invokeMethod<Uint8List>('videoCover', {'path': path});
    } catch (_) {
      return null;
    }
  }
}

class Cover extends StatefulWidget {
  const Cover(this.item, {super.key, this.width = 640});
  final MediaItem item;
  final int width;
  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  late Future<Uint8List?> _frame;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(Cover old) {
    super.didUpdateWidget(old);
    if (old.item.file.path != widget.item.file.path ||
        old.item.video != widget.item.video) {
      _load();
    }
  }

  void _load() {
    if (widget.item.video) {
      _frame = VideoFrames.get(widget.item.file.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.primaryContainer,
      child: Center(
        child: Icon(
          item.video ? Icons.movie_outlined : Icons.broken_image_outlined,
          color: colors.primary,
        ),
      ),
    );
    if (item.video) {
      return FutureBuilder<Uint8List?>(
        key: ValueKey(item.file.path),
        future: _frame,
        builder: (_, s) => s.hasData
            ? Image.memory(
                s.requireData!,
                fit: BoxFit.cover,
                cacheWidth: widget.width,
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      );
    }
    return Image.file(
      item.file,
      fit: BoxFit.cover,
      cacheWidth: widget.width,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

void showPhotos(BuildContext context, List<MediaItem> photos, int index) {
  Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _Gallery(photos, index)),
  );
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
    final photos = widget.items.where((m) => m.photo).toList();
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
              : item.video
              ? ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  tileColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                  leading: const Icon(Icons.play_circle_fill_rounded, size: 36),
                  title: const Text('播放视频'),
                  trailing: Text(
                    durationText(Duration(milliseconds: item.durationMs ?? 0)),
                  ),
                  onTap: _loading
                      ? null
                      : () {
                          _player?.pause();
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => _Movie(item),
                            ),
                          );
                        },
                )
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

class _Movie extends StatefulWidget {
  const _Movie(this.item);
  final MediaItem item;
  @override
  State<_Movie> createState() => _MovieState();
}

class _MovieState extends State<_Movie> with WidgetsBindingObserver {
  // Manage lifecycle here so an automatic resume cannot play behind the lock.
  late final _player = VideoPlayerController.file(
    widget.item.file,
    videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
  );
  bool _error = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _player.value.isInitialized) {
      _player.pause();
    }
  }

  Future<void> _start() async {
    try {
      await _player.initialize();
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _player.play();
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: const Text('视频'),
    ),
    body: SafeArea(
      child: ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: _player,
        builder: (context, v, _) {
          if (v.hasError || _error) {
            return const Center(
              child: Text(
                '无法播放，请检查文件或视频编码',
                style: TextStyle(color: Colors.white),
              ),
            );
          }
          if (!v.isInitialized) {
            return const Center(child: CircularProgressIndicator());
          }
          void toggle() {
            v.isPlaying ? _player.pause() : _player.play();
          }

          return Column(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: toggle,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: v.aspectRatio,
                      child: VideoPlayer(_player),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 16, 12),
                child: Row(
                  children: [
                    IconButton(
                      color: Colors.white,
                      onPressed: toggle,
                      tooltip: v.isPlaying ? '暂停' : '播放',
                      icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow),
                    ),
                    Expanded(
                      child: VideoProgressIndicator(
                        _player,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(
                          vertical: 20,
                          horizontal: 12,
                        ),
                        colors: VideoProgressColors(
                          playedColor: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    Text(
                      '${durationText(v.position)} / ${durationText(v.duration)}',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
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
      foregroundColor: Colors.white,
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
