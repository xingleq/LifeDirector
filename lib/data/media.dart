part of 'journal.dart';

class MediaItem {
  const MediaItem(
    this.id,
    this.file,
    this.audio,
    this.durationMs, {
    this.audioTitle = '',
    this.audioCategory = '',
    this.audioFavorite = false,
    this.video = false,
    this.removed = false,
  });
  final String audioTitle, audioCategory;
  final bool audioFavorite;
  final bool video;
  final bool removed;
  bool get photo => !audio && !video;
  factory MediaItem.fromRow(QueryRow row, File file) => MediaItem(
    row.read('id'),
    file,
    row.read<String>('kind') == 'audio',
    row.readNullable<int>('duration_ms'),
    audioTitle: row.read('audio_title'),
    audioCategory: row.read('audio_category'),
    audioFavorite: row.read<int>('audio_favorite') == 1,
    video: row.read<String>('kind') == 'video',
    removed: row.readNullable<int>('removed_at') != null,
  );
  final String id;
  final File file;
  final bool audio;
  final int? durationMs;
}

enum Capture { camera, gallery, album, voice, video, videoGallery }

typedef Inspection = ({Note? taken, int? duration});
typedef Inspector = Future<Inspection> Function(File, bool);

Future<Inspection> inspectMedia(
  File file,
  bool timed, {
  bool video = false,
}) async {
  const channel = MethodChannel('app.lifedirector.mobile/storage');
  final result = await channel.invokeMapMethod<String, dynamic>('inspect', {
    'path': file.path,
    'timed': timed,
    'video': video,
  });
  return (
    duration: result?['duration'] as int?,
    taken: exifTime(result?['date'], result?['offset']),
  );
}

Note? exifTime(String? date, String? offset) {
  if (date == null ||
      !RegExp(r'^\d{4}:\d\d:\d\d \d\d:\d\d:\d\d$').hasMatch(date)) {
    return null;
  }
  final iso = date.substring(0, 10).replaceAll(':', '-') + date.substring(10);
  final wall = DateTime.tryParse('${iso}Z');
  if (wall == null ||
      wall.year < 1 ||
      wall.toIso8601String().substring(0, 19) != iso.replaceFirst(' ', 'T')) {
    return null;
  }
  if (offset == null || !RegExp(r'^[+-]\d\d:[0-5]\d$').hasMatch(offset)) {
    return Note.at(DateTime.parse(iso));
  }
  final utc = DateTime.tryParse(iso + offset);
  if (utc == null) return null;
  final minutes = wall.difference(utc).inMinutes;
  if (minutes.abs() > 840) return null;
  return Note('', '', utc.millisecondsSinceEpoch, minutes);
}

class PendingCapture {
  PendingCapture(
    this.folder,
    this.kind,
    this.entryId,
    this.append,
    this.started, [
    this.capsuleId,
  ]);
  final String? capsuleId;
  final Directory folder;
  final Capture kind;
  final String entryId;
  final bool append;
  final Note started;
  File get plan => File(p.join(folder.path, 'album.json'));
  File get recording => File(p.join(folder.path, 'take.m4a'));
  File get manifest => File(p.join(folder.path, 'files.json'));
  File get request => File(p.join(folder.path, 'request.json'));

  // Retire both manifests together. If cleanup is interrupted the next
  // capture must never inherit this selection or attach it to another entry.
  Future<void> retire() async {
    if (!await folder.exists()) return;
    final retired = await folder.rename(
      p.join(folder.parent.path, 'done-${const Uuid().v4()}'),
    );
    try {
      await retired.delete(recursive: true);
    } on FileSystemException {
      // Retry cleanup next time the app opens.
    }
  }

  Future<void> select(List<File> sources) async {
    if (sources.isEmpty || await manifest.exists()) throw StateError('无效的选择');
    await _writeOnce(manifest, [
      for (final source in sources)
        {
          'id': const Uuid().v4(),
          'source': source.path,
          'extension': kind == Capture.voice ? '.m4a' : _suffix(source),
        },
    ]);
  }

  String _suffix(File file) {
    final ext = p.extension(file.path).toLowerCase();
    return RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(ext) ? ext : '.img';
  }
}

Future<void> _writeOnce(File file, Object data) async {
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(jsonEncode(data), flush: true);
  await temp.rename(file.path);
}

// Keep the isolate closure separate from the transaction and its Drift connection.
Future<({int size, String digest})> _copyInBackground(
  String input,
  String path,
) => Isolate.run(() => _stage(input, path));

// Never publish a partially copied file. A completed rename can be reused on retry.
Future<({int size, String digest})> _stage(String source, String target) async {
  final file = File(target);
  if (!await file.exists()) {
    final input = File(source);
    final size = await input.length();
    if (size == 0) throw const FormatException('空文件');
    final tmp = File('$target.part');
    await input.openRead().pipe(tmp.openWrite());
    if (await tmp.length() != size) throw const FormatException('复制不完整');
    await tmp.rename(target);
  }
  final digest = await sha256.bind(file.openRead()).first;
  return (size: await file.length(), digest: digest.toString());
}

extension MediaStorage on EntryRepository {
  bool get hasStorage => _db.directory != null;
  Directory get _pending => Directory(p.join(_db.directory!.path, 'pending'));
  File _file(String relative) {
    if (!RegExp(r'^media/[a-f0-9-]{36}\.[a-z0-9]{1,8}$').hasMatch(relative)) {
      throw const FormatException('无效的素材路径');
    }
    return File(p.join(_db.directory!.path, relative));
  }

  Future<bool> _hasMedia(String id) async =>
      await _db
          .customSelect(
            'SELECT 1 FROM media_assets WHERE entry_id=? AND removed_at IS NULL LIMIT 1',
            variables: [Variable(id)],
          )
          .getSingleOrNull() !=
      null;

  Future<PendingCapture> beginCapture(
    Capture kind, {
    String? entryId,
    String? capsuleId,
  }) async {
    if (capsuleId != null &&
        (entryId != null ||
            ![Capture.gallery, Capture.voice, Capture.camera].contains(kind))) {
      throw ArgumentError('胶囊仅支持照片和录音');
    }
    if (await pendingCapture() != null) throw StateError('还有未保存的素材');
    final folder = await Directory(
      p.join(_pending.path, 'capture'),
    ).create(recursive: true);
    final op = PendingCapture(
      folder,
      kind,
      entryId ?? const Uuid().v4(),
      entryId != null,
      Note.at(DateTime.now()),
      capsuleId,
    );
    await _writeOnce(op.request, {
      'kind': kind.name,
      'capsule': capsuleId,
      'entry': op.entryId,
      'append': op.append,
      'time': op.started.occurredAt,
      'offset': op.started.offsetMinutes,
    });
    return op;
  }

  Future<PendingCapture?> pendingCapture() async {
    final folder = Directory(p.join(_pending.path, 'capture'));
    final request = File(p.join(folder.path, 'request.json'));
    if (!await request.exists()) return null;
    final data = jsonDecode(await request.readAsString());
    return PendingCapture(
      folder,
      Capture.values.byName(data['kind']),
      data['entry'],
      data['append'],
      Note('', '', data['time'], data['offset']),
      data['capsule'],
    );
  }

  Future<void> commitCapture(
    PendingCapture op, {
    Inspector? inspect,
    void Function(int, int)? progress,
  }) async {
    final sources = jsonDecode(await op.manifest.readAsString()) as List;
    if (sources.isEmpty) throw StateError('没有素材');
    if (op.kind == Capture.album) throw StateError('请先确认分组');
    final firstId = sources.first['id'] as String;
    final existing = await _db
        .customSelect(
          op.capsuleId == null
              ? 'SELECT entry_id FROM media_assets WHERE id=?'
              : 'SELECT capsule_id AS entry_id FROM capsule_assets WHERE id=?',
          variables: [Variable(firstId)],
        )
        .getSingleOrNull();
    // A process may have exited after the transaction and before cleanup.
    if (existing == null) {
      await Directory(
        p.join(_db.directory!.path, 'media'),
      ).create(recursive: true);
      final audio = op.kind == Capture.voice;
      final video = op.kind == Capture.video || op.kind == Capture.videoGallery;
      final batch =
          <
            ({String id, String path, int size, String digest, Inspection info})
          >[];
      for (final source in sources) {
        final id = source['id'] as String;
        final path = 'media/$id${source['extension']}';
        final file = _file(path);
        final input = source['source'] as String;
        if (!await file.exists()) {
          await ensureSpace(await File(input).length());
        }
        final result = await _copyInBackground(input, file.path);
        final info = inspect == null
            ? await inspectMedia(file, audio || video, video: video)
            : await inspect(file, audio || video);
        batch.add((
          id: id,
          path: path,
          size: result.size,
          digest: result.digest,
          info: info,
        ));
        progress?.call(batch.length, sources.length);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final key = Variable(op.entryId);
      await _db.transaction(() async {
        if (op.capsuleId != null) {
          for (final item in batch) {
            await _insertLetterAsset(
              op.capsuleId!,
              item.id,
              item.path,
              audio ? 'audio' : 'photo',
              item.size,
              item.digest,
              item.info.duration,
            );
          }
          return;
        }
        if (op.append) {
          final count = await _db.customUpdate(
            'UPDATE entries SET updated_at=? WHERE id=? AND deleted_at IS NULL',
            variables: [Variable(now), key],
          );
          if (count != 1) throw StateError('目标记录不存在或已移入回收站');
        } else {
          final time = op.kind == Capture.gallery
              ? batch.first.info.taken ?? op.started
              : op.started;
          await _db.customInsert(
            '''
            INSERT INTO entries(id, occurred_at, offset_minutes, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?)
          ''',
            variables: [
              key,
              Variable(time.occurredAt),
              Variable(time.offsetMinutes),
              Variable(now),
              Variable(now),
            ],
          );
        }
        final row = await _db
            .customSelect(
              'SELECT coalesce(max(position), -1) + 1 AS pos FROM media_assets WHERE entry_id=?',
              variables: [key],
            )
            .getSingle();
        var position = row.read<int>('pos');
        for (final item in batch) {
          await _db.customInsert(
            '''
            INSERT INTO media_assets(id, entry_id, kind, relative_path, byte_size,
              sha256, duration_ms, captured_at, added_at, position)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
            variables: [
              Variable(item.id),
              key,
              Variable(
                audio
                    ? 'audio'
                    : video
                    ? 'video'
                    : 'photo',
              ),
              Variable(item.path),
              Variable(item.size),
              Variable(item.digest),
              Variable<int>(item.info.duration),
              Variable<int>(
                item.info.taken?.occurredAt ??
                    (op.kind == Capture.gallery ||
                            op.kind == Capture.videoGallery
                        ? null
                        : op.started.occurredAt),
              ),
              Variable(now),
              Variable(position++),
            ],
          );
        }
      });
    } else if (existing.read<String>('entry_id') !=
        (op.capsuleId ?? op.entryId)) {
      throw StateError('附件归属不一致');
    }
    await op.retire();
  }

  Future<void> discardCapture(PendingCapture op) async {
    if (await op.manifest.exists()) {
      final sources = jsonDecode(await op.manifest.readAsString()) as List;
      for (final source in sources) {
        await _removeUnreferenced(
          'media/${source['id']}${source['extension']}',
        );
      }
    }
    await op.retire();
  }

  Future<void> _removeUnreferenced(String path) async {
    final row = await _db
        .customSelect(
          'SELECT 1 FROM library_files WHERE relative_path=?',
          variables: [Variable(path)],
        )
        .getSingleOrNull();
    if (row != null) return;
    final file = _file(path);
    for (final candidate in [file, File('${file.path}.part')]) {
      if (await candidate.exists()) await candidate.delete();
    }
  }

  Future<File> _markPurge(List<QueryRow> rows) async {
    await _pending.create(recursive: true);
    final marker = File(p.join(_pending.path, '${const Uuid().v4()}.json'));
    await _writeOnce(
      marker,
      rows.map((row) => row.read<String>('relative_path')).toList(),
    );
    return marker;
  }

  Future<void> _finishPurge(File marker) async {
    for (final path in jsonDecode(await marker.readAsString()) as List) {
      await _removeUnreferenced(path);
    }
    await marker.delete();
  }

  Future<void> resumePurges() async {
    if (!await _pending.exists()) return;
    await for (final marker in _pending.list(followLinks: false)) {
      if (marker is Directory &&
          RegExp(r'^done-[a-f0-9-]{36}$').hasMatch(p.basename(marker.path))) {
        await marker.delete(recursive: true);
      }
      if (marker is File && marker.path.endsWith('.json')) {
        await _finishPurge(marker);
      }
    }
  }
}
