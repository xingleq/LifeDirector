part of 'journal.dart';

class AlbumPhoto {
  AlbumPhoto(
    this.id,
    this.source,
    this.path,
    this.size,
    this.digest,
    this.taken,
    this.duplicate,
  ) : date = taken?.wallTime,
      selected = !duplicate;
  final String id, source, path, digest;
  final int size;
  final Note? taken;
  final bool duplicate;
  DateTime? date;
  bool selected;
  DateTime? get day =>
      date == null ? null : DateTime.utc(date!.year, date!.month, date!.day);
}

class AlbumPlan {
  AlbumPlan(this.photos, {this.unreadable = 0});
  final int unreadable;
  final List<AlbumPhoto> photos;
  final targets = <DateTime, String>{};
  Iterable<AlbumPhoto> get selected => photos.where((p) => p.selected);
  int get bytes => selected.fold(0, (n, p) => n + p.size);
  Map<DateTime, List<AlbumPhoto>> get groups {
    final groups = <DateTime, List<AlbumPhoto>>{};
    for (final photo in selected) {
      if (photo.day != null) (groups[photo.day!] ??= []).add(photo);
    }
    return groups;
  }
}

extension AlbumImport on EntryRepository {
  Future<AlbumPlan> previewAlbum(
    PendingCapture op, {
    Inspector? inspect,
    void Function(int, int)? progress,
  }) async {
    if (op.kind != Capture.album || op.append) throw ArgumentError('无效的相册任务');
    final sources = jsonDecode(await op.manifest.readAsString()) as List;
    final photos = <AlbumPhoto>[];
    final seen = <String>{};
    var unreadable = 0;
    for (final s in sources) {
      final file = File(s['source']);
      final int size;
      final Inspection info;
      final String hash;
      try {
        size = await file.length();
        if (size == 0) throw const FormatException('空文件');
        info = await (inspect ?? inspectMedia)(file, false);
        hash = await Isolate.run(() => _fileHash(file, null));
      } catch (error) {
        if (error is! FileSystemException &&
            error is! FormatException &&
            !(error is PlatformException && error.code == 'unreadable')) {
          rethrow;
        }
        unreadable++;
        progress?.call(photos.length + unreadable, sources.length);
        continue;
      }
      final duplicate =
          !seen.add(hash) ||
          await _db
                  .customSelect(
                    '''
        SELECT 1 FROM media_assets m JOIN public_entries e ON m.entry_id=e.id
        WHERE m.sha256=? AND m.byte_size=? AND m.removed_at IS NULL AND e.deleted_at IS NULL LIMIT 1
      ''',
                    variables: [Variable(hash), Variable(size)],
                  )
                  .getSingleOrNull() !=
              null;
      photos.add(
        AlbumPhoto(
          s['id'],
          file.path,
          "media/${s['id']}${s['extension']}",
          size,
          hash,
          info.taken,
          duplicate,
        ),
      );
      progress?.call(photos.length + unreadable, sources.length);
    }
    return AlbumPlan(photos, unreadable: unreadable);
  }

  // Keep transient paths outside the backed-up library. Publish the complete
  // plan before copying. After interruption the same attachment IDs are reused.
  Future<void> confirmAlbum(PendingCapture op, AlbumPlan plan) async {
    if (op.kind != Capture.album ||
        plan.selected.isEmpty ||
        plan.selected.any((p) => p.day == null)) {
      throw StateError('请确认日期');
    }
    await ensureSpace(plan.bytes);
    final groups = <Map<String, Object>>[];
    for (final group in plan.groups.entries) {
      final target = plan.targets[group.key];
      final day = group.key;
      final time =
          group.value
              .map((p) => p.taken)
              .whereType<Note>()
              .where((n) => _midnight(n.wallTime) == _midnight(day))
              .toList()
            ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
      final note =
          time.firstOrNull ??
          Note.at(DateTime(day.year, day.month, day.day, 12));
      groups.add({
        'entry': target ?? const Uuid().v4(),
        'append': target != null,
        'time': note.occurredAt,
        'offset': note.offsetMinutes,
        'files': [
          for (final photo in group.value)
            {
              'id': photo.id,
              'path': photo.path,
              'source': photo.source,
              'size': photo.size,
              'hash': photo.digest,
              'taken': photo.taken?.occurredAt,
            },
        ],
      });
    }
    await _writeOnce(op.plan, groups);
  }

  Future<int> importAlbum(
    PendingCapture op, {
    void Function(int, int)? progress,
  }) async {
    if (op.kind != Capture.album) throw StateError('无效的相册任务');
    final groups = jsonDecode(await op.plan.readAsString()) as List;
    final photos = groups.expand((g) => g['files'] as List).toList();
    final done = await _db
        .customSelect(
          'SELECT entry_id FROM media_assets WHERE id=?',
          variables: [Variable<String>(photos.first['id'])],
        )
        .getSingleOrNull();
    if (done == null) {
      await Directory(p.join(_home.path, 'media')).create(recursive: true);
      for (final (i, pic) in photos.indexed) {
        final file = _file(pic['path']);
        if (!await file.exists()) await ensureSpace(pic['size']);
        final result = await _copyInBackground(pic['source'], file.path);
        if (result.digest != pic['hash'] || result.size != pic['size']) {
          throw const FormatException('原图已变更');
        }
        progress?.call(i + 1, photos.length);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        for (final g in groups) {
          final id = g['entry'] as String;
          if (g['append'] == true) {
            if (await getEntry(id) == null) throw StateError('目标手记不可用');
            await _touch(id);
          } else {
            await _db.customStatement(
              'INSERT INTO entries(id,occurred_at,offset_minutes,created_at,updated_at) VALUES(?,?,?,?,?)',
              [id, g['time'], g['offset'], now, now],
            );
          }
          var index =
              (await _db
                      .customSelect(
                        'SELECT coalesce(max(position),-1)+1 AS n FROM media_assets WHERE entry_id=?',
                        variables: [Variable(id)],
                      )
                      .getSingle())
                  .read<int>('n');
          for (final f in g['files']) {
            await _db.customStatement(
              "INSERT INTO media_assets(id,entry_id,kind,relative_path,byte_size,sha256,captured_at,added_at,position) VALUES(?,?,'photo',?,?,?,?,?,?)",
              [
                f['id'],
                id,
                f['path'],
                f['size'],
                f['hash'],
                f['taken'],
                now,
                index++,
              ],
            );
          }
        }
      });
    } else if (done.read<String>('entry_id') != groups.first['entry']) {
      throw StateError('相册目标已变化');
    }
    await op.retire();
    return photos.length;
  }
}
