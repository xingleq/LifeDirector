part of 'journal.dart';

class InsufficientSpace implements Exception {
  const InsufficientSpace(this.requiredBytes, this.free);
  final int requiredBytes, free;
}

Future<int?> availableBytes() async {
  if (!Platform.isAndroid) return null;
  try {
    return await _storage.invokeMethod<int>('availableBytes');
  } on PlatformException {
    return null;
  }
}

Future<void> ensureSpace(int bytes, {int? available}) async {
  final free = available ?? await availableBytes();
  final needed = bytes + 32 * 1024 * 1024;
  if (free != null && free < needed) throw InsufficientSpace(needed, free);
}

enum StorageGroup { active, removed, trash }

const _groupSql = """CASE WHEN e.deleted_at IS NOT NULL THEN 'trash'
  WHEN m.removed_at IS NOT NULL THEN 'removed' ELSE 'active' END""";

class StorageReport {
  const StorageReport(
    this.groups,
    this.trashedEntries,
    this.databaseBytes,
    this.freeBytes,
    this.previousBytes,
    this.capsuleBytes,
  );
  final Map<StorageGroup, Map<String, MediaTotals>> groups;
  final int trashedEntries, databaseBytes, capsuleBytes;
  final int? freeBytes, previousBytes;
  int bytes(StorageGroup g) =>
      groups[g]!.values.fold(0, (sum, m) => sum + m.bytes);
  int count(StorageGroup g) =>
      groups[g]!.values.fold(0, (sum, m) => sum + m.count);
  int get reclaimable =>
      bytes(StorageGroup.removed) + bytes(StorageGroup.trash);
  int get originals => bytes(StorageGroup.active) + reclaimable + capsuleBytes;
}

class StoredItem {
  const StoredItem(
    this.group,
    this.entryId,
    this.note,
    this.bytes,
    this.count,
    this.media,
  );
  final StorageGroup group;
  final String entryId;
  final Note note;
  final int bytes, count;
  // A trash row represents an entire entry including its draft and removed media.
  final MediaItem? media;
  String get id => media?.id ?? entryId;
}

Future<int> _directorySize(String path) => Isolate.run(() {
  int total = 0;
  final dir = Directory(path);
  if (dir.existsSync()) {
    for (final file in dir.listSync(recursive: true, followLinks: false)) {
      if (file is File) total += file.lengthSync();
    }
  }
  return total;
});

extension LibrarySpace on EntryRepository {
  Future<StorageReport> storageReport() async {
    final groups = {
      for (final g in StorageGroup.values) g: <String, MediaTotals>{},
    };
    final rows = await _db.customSelect('''
    SELECT $_groupSql AS bucket,m.kind,count(*) AS n,sum(m.byte_size) AS bytes,
           coalesce(sum(m.duration_ms),0) AS duration
    FROM media_assets m JOIN entries e ON e.id=m.entry_id GROUP BY bucket,m.kind
  ''').get();
    for (final row in rows) {
      final key = StorageGroup.values.byName(row.read<String>('bucket'));
      groups[key]![row.read<String>('kind')] = _totals(row);
    }
    final trashed = await _db
        .customSelect(
          'SELECT count(*) AS n FROM public_entries WHERE deleted_at IS NOT NULL',
        )
        .getSingle();
    int? free, previous;
    var database = 0;
    if (hasStorage) {
      free = await availableBytes();
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        final file = File(p.join(_home.path, 'life.db$suffix'));
        if (await file.exists()) database += await file.length();
      }
      final name = (await _active(_libraries)).previous;
      if (name != null) {
        previous = await _directorySize(p.join(_libraries.path, name));
      }
    }
    return StorageReport(
      groups,
      trashed.read<int>('n'),
      database,
      free,
      previous,
      (await _db
              .customSelect(
                'SELECT coalesce(sum(byte_size),0) AS n FROM capsule_assets',
              )
              .getSingle())
          .read<int>('n'),
    );
  }

  Future<List<StoredItem>> storedItems(
    StorageGroup group, {
    String? kind,
    int limit = 40,
    int offset = 0,
  }) async {
    if (group == StorageGroup.trash) {
      final rows = await _db
          .customSelect(
            '''
      SELECT e.*,count(m.id) AS n,coalesce(sum(m.byte_size),0) AS bytes
      FROM public_entries e LEFT JOIN media_assets m ON m.entry_id=e.id
      WHERE e.deleted_at IS NOT NULL GROUP BY e.id ORDER BY bytes DESC,e.id
      LIMIT ? OFFSET ?
    ''',
            variables: [Variable(limit), Variable(offset)],
          )
          .get();
      return [
        for (final r in rows)
          StoredItem(
            group,
            r.read<String>('id'),
            Note.fromRow(r),
            r.read<int>('bytes'),
            r.read<int>('n'),
            null,
          ),
      ];
    }
    final rows = await _db
        .customSelect(
          '''
     SELECT m.*,e.title,e.body,e.occurred_at,e.offset_minutes FROM media_assets m
     JOIN public_entries e ON e.id=m.entry_id WHERE e.deleted_at IS NULL
     AND m.removed_at IS ${group == StorageGroup.removed ? 'NOT NULL' : 'NULL'}
     ${kind == null ? '' : 'AND m.kind=?'} ORDER BY m.byte_size DESC,m.id LIMIT ? OFFSET ?
   ''',
          variables: [
            if (kind != null) Variable(kind),
            Variable(limit),
            Variable(offset),
          ],
        )
        .get();
    return [
      for (final r in rows)
        StoredItem(
          group,
          r.read<String>('entry_id'),
          Note.fromRow(r),
          r.read<int>('byte_size'),
          1,
          MediaItem.fromRow(r, _file(r.read('relative_path'))),
        ),
    ];
  }

  // Verify the selection again inside the transaction. Only delete files after
  // commit and use the same restart-safe cleanup markers as single-item purge.
  Future<void> purgeSelection(List<StoredItem> items) async {
    if (items.isEmpty) return;
    await _ready();
    final group = items.first.group;
    if (group == StorageGroup.active || items.any((i) => i.group != group)) {
      throw StateError('只能清理已移除附件或回收站');
    }
    File? marker;
    await _db.transaction(() async {
      final paths = <QueryRow>[];
      for (final item in items) {
        if (group == StorageGroup.removed) {
          final args = [
            Variable(item.id),
            Variable(item.entryId),
            Variable(item.bytes),
          ];
          const where =
              'id=? AND entry_id=? AND byte_size=? AND removed_at IS NOT NULL';
          await _touch(item.entryId);
          paths.add(
            await _db
                .customSelect(
                  'SELECT relative_path FROM media_assets WHERE $where',
                  variables: args,
                )
                .getSingle(),
          );
          await _db.customUpdate(
            'DELETE FROM media_assets WHERE $where',
            variables: args,
          );
        } else {
          final args = [Variable(item.entryId)];
          final files = await _db
              .customSelect(
                'SELECT relative_path,byte_size FROM media_assets WHERE entry_id=?',
                variables: args,
              )
              .get();
          if (files.length != item.count ||
              files.fold<int>(0, (s, r) => s + r.read<int>('byte_size')) !=
                  item.bytes) {
            throw StateError('回收站内容已改变');
          }
          paths.addAll(files);
          await _db.customUpdate(
            'DELETE FROM media_assets WHERE entry_id=?',
            variables: args,
          );
          final n = await _db.customUpdate(
            'DELETE FROM entries WHERE id=? AND deleted_at IS NOT NULL',
            variables: args,
          );
          if (n != 1) throw StateError('记录已恢复');
        }
      }
      if (paths.isNotEmpty) marker = await _markPurge(paths);
    });
    if (marker != null) await _finishPurge(marker!);
  }
}
