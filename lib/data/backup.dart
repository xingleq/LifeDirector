part of 'journal.dart';

const _storage = MethodChannel('app.lifedirector.mobile/storage');
const _picker = MethodChannel('app.lifedirector.mobile/backup');
final _libraryName = RegExp(r'^(main|restore-[0-9a-f-]{36})$');
File _pointer(Directory libraries) =>
    File(p.join(libraries.parent.path, 'active'));

Future<({String current, String? previous})> _active(
  Directory libraries,
) async {
  final file = _pointer(libraries);
  if (!await file.exists()) return (current: 'main', previous: null);
  final data = jsonDecode(await file.readAsString());
  final current = data['current'] as String;
  final previous = data['previous'] as String?;
  if (!_libraryName.hasMatch(current) ||
      previous == current ||
      previous != null && !_libraryName.hasMatch(previous)) {
    throw const FormatException('无效的资料库标识');
  }
  return (current: current, previous: previous);
}

Future<File> activeFile(Directory libraries, {bool clean = false}) async {
  final names = await _active(libraries);
  final file = File(p.join(libraries.path, names.current, 'life.db'));
  if (await _pointer(libraries).exists() && !await file.exists()) {
    throw StateError('资料库不存在');
  }
  if (clean && await libraries.exists()) {
    await for (final dir in libraries.list(followLinks: false)) {
      final name = p.basename(dir.path);
      if (dir is Directory &&
          name != names.current &&
          name != names.previous &&
          (RegExp(r'^export-[a-f0-9-]{36}$').hasMatch(name) ||
              name.startsWith('restore-') && _libraryName.hasMatch(name))) {
        try {
          await dir.delete(recursive: true);
        } on FileSystemException {
          /* Retry after restart. */
        }
      }
    }
  }
  return file;
}

class BackupInfo {
  BackupInfo(this.manifest);
  final Map<String, dynamic> manifest;
  int get count => manifest['records'];
  int get files => (manifest['files'] as List).length - 1;
  int get size => manifest['bytes'];
  int get revision => manifest['revision'];
  DateTime? get start => _date('start');
  DateTime? get end => _date('end');
  DateTime get created => _date('created')!;
  DateTime? _date(String key) => manifest[key] == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(manifest[key]);
}

// Read only the standalone SQLite snapshot, so the revision and the original
// files are from the same point in time. Keep hashing off the Flutter thread.
Future<BackupInfo> _snapshotInfo(
  String directory,
  String schema, {
  bool restoring = false,
}) async {
  final file = File(p.join(directory, 'life.db'));
  final manifest = File(p.join(directory, 'manifest.json'));
  final original = restoring
      ? jsonDecode(await manifest.readAsString()) as Map<String, dynamic>
      : null;
  final db = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
  final expected = sql.sqlite3.openInMemory();
  try {
    db.execute('PRAGMA trusted_schema=OFF');
    expected.execute(schema);
    Object? scalar(String statement) =>
        db.select(statement).single.values.first;
    const objects =
        "SELECT type,name,tbl_name,replace(sql,char(13)||char(10),char(10)) AS sql FROM sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY type,name";
    if (scalar('PRAGMA user_version') != 1 ||
        jsonEncode(db.select(objects).map((r) => Map.of(r)).toList()) !=
            jsonEncode(
              expected.select(objects).map((r) => Map.of(r)).toList(),
            ) ||
        scalar('PRAGMA integrity_check') != 'ok' ||
        db.select('PRAGMA foreign_key_check').isNotEmpty) {
      throw const FormatException('数据库结构或完整性异常');
    }
    final length = await file.length();
    final files = <Map<String, dynamic>>[
      {
        'path': 'life.db',
        'size': length,
        'sha256': (await sha256.bind(file.openRead()).first).toString(),
      },
    ];
    var bytes = length;
    for (final row in db.select(
      'SELECT id,relative_path,byte_size,sha256 FROM media_assets ORDER BY relative_path',
    )) {
      final path = row['relative_path'] as String;
      if (!path.startsWith('media/${row['id']}.') ||
          !RegExp(r'^media/[a-f0-9-]{36}\.[a-z0-9]{1,8}$').hasMatch(path)) {
        throw const FormatException('素材路径非法');
      }
      final size = row['byte_size'] as int;
      if (restoring && await File(p.join(directory, path)).length() != size) {
        throw const FormatException('素材缺失');
      }
      bytes += size;
      files.add({'path': path, 'size': size, 'sha256': row['sha256']});
    }
    final info = <String, dynamic>{
      'format': 1,
      'schema': 1,
      'library': scalar('SELECT library_id FROM library_info'),
      'snapshot': original == null
          ? const Uuid().v4()
          : original['snapshot'] as String,
      'created': original == null
          ? DateTime.now().millisecondsSinceEpoch
          : original['created'] as int,
      'revision': scalar('SELECT coalesce(max(revision),0) FROM local_changes'),
      'records': scalar('SELECT count(*) FROM entries'),
      'start': scalar('SELECT min(occurred_at) FROM entries'),
      'end': scalar('SELECT max(occurred_at) FROM entries'),
      'bytes': bytes,
      'files': files,
    };
    if (restoring) {
      if (jsonEncode(info) != jsonEncode(original)) {
        throw const FormatException('清单与数据库不匹配');
      }
    } else {
      await _writeOnce(manifest, info);
    }
    return BackupInfo(info);
  } finally {
    db.close();
    expected.close();
  }
}

Future<BackupInfo> _inspectSnapshot(
  String path,
  String schema,
  bool restoring,
) => Isolate.run(() => _snapshotInfo(path, schema, restoring: restoring));

class BackupStatus {
  const BackupStatus(this.bytes, this.last, this.changes, this.hasPrevious);
  final int bytes;
  final DateTime? last;
  final Map<String, int> changes;
  final bool hasPrevious;
}

extension LibraryBackups on EntryRepository {
  Directory get _home => _db.directory!;
  Directory get _libraries => _home.parent;
  File get _exportState => File(p.join(_home.path, 'export-state.json'));

  Future<BackupStatus> backupStatus() async {
    final state = await _exportState.exists()
        ? jsonDecode(await _exportState.readAsString())
        : null;
    final rows = await _db
        .customSelect(
          'SELECT entity_type,operation,count(*) AS n FROM local_changes WHERE revision>? GROUP BY entity_type,operation',
          variables: [Variable<int>(state?['revision'] ?? 0)],
        )
        .get();
    final bytes = await _db
        .customSelect(
          'SELECT coalesce(sum(byte_size),0) AS bytes FROM media_assets',
        )
        .getSingle();
    return BackupStatus(
      bytes.read<int>('bytes'),
      state == null ? null : DateTime.fromMillisecondsSinceEpoch(state['time']),
      {
        for (final r in rows)
          "${r.read<String>('entity_type')}.${r.read<String>('operation')}": r
              .read<int>('n'),
      },
      (await _active(_libraries)).previous != null,
    );
  }

  Future<void> _ready() async {
    if (await pendingCapture() != null) throw StateError('请先处理尚未保存的素材');
  }

  Future<BackupInfo?> exportBackup(
    String password, {
    void Function(String)? progress,
  }) async {
    await _ready();
    if (password.isEmpty) throw ArgumentError('请输入密码');
    final uri = await _picker.invokeMethod<String>('choose', {
      'name': 'LifeDirector-${DateTime.now().millisecondsSinceEpoch}.tar.age',
    });
    if (uri == null) return null;
    final temp = await Directory(
      p.join(_libraries.path, 'export-${const Uuid().v4()}'),
    ).create();
    try {
      progress?.call('正在检查数据库快照…');
      await _db.customStatement('VACUUM INTO ?', [
        p.join(temp.path, 'life.db'),
      ]);
      final info = await _inspectSnapshot(temp.path, _db._schema, false);
      final args = {
        'folder': temp.path,
        'uri': uri,
        'root': _home.path,
        'password': password,
      };
      progress?.call('正在加密写入 ${info.files} 份附件…');
      await _storage.invokeMethod<void>('write', args);
      progress?.call('正在回读文件并核对摘要…');
      await _storage.invokeMethod<void>('verify', args);
      await _writeOnce(_exportState, {
        'revision': info.revision,
        'time': DateTime.now().millisecondsSinceEpoch,
      });
      return info;
    } finally {
      await _discardTemp(temp);
    }
  }

  Future<bool> restoreBackup(
    String password,
    Future<bool> Function(BackupInfo) confirm, {
    void Function(String)? progress,
  }) async {
    await _ready();
    if ((await _active(_libraries)).previous != null) {
      throw StateError('请先处理上次保留的旧库');
    }
    final uri = await _picker.invokeMethod<String>('choose');
    if (uri == null) return false;
    final stage = await Directory(
      p.join(_libraries.path, 'restore-${const Uuid().v4()}'),
    ).create();
    try {
      progress?.call('正在解密并核对全部附件…');
      await _storage.invokeMethod<void>('read', {
        'folder': stage.path,
        'uri': uri,
        'password': password,
      });
      progress?.call('正在校验数据库和文件清单…');
      final info = await _inspectSnapshot(stage.path, _db._schema, true);
      if (!await confirm(info)) return false;
      progress?.call('正在切换资料库…');
      await File(p.join(stage.path, 'manifest.json')).delete();
      await _switch(stage);
      return true;
    } finally {
      if (_home.path != stage.path) await _discardTemp(stage);
    }
  }

  Future<void> _discardTemp(Directory dir) async {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      /* cleaned on next startup */
    }
  }

  Future<void> _switch(Directory dir) async {
    final file = File(p.join(dir.path, 'life.db'));
    if (!await file.exists()) throw StateError('资料库不存在');
    final old = _db;
    // The staging file has its own executor. Both must stay open until
    // the pointer rename succeeds, otherwise a failed switch loses the UI.
    if (await FileSystemEntity.identical(
      file.path,
      p.join(_home.path, 'life.db'),
    )) {
      throw StateError('不能重复打开当前资料库');
    }
    final next = await JournalDatabase.open(file: file);
    try {
      await EntryRepository(next).list(limit: 1);
      await _writeOnce(_pointer(_libraries), {
        'current': p.basename(dir.path),
        'previous': p.basename(_home.path),
      });
    } catch (_) {
      await next.close();
      rethrow;
    }
    _db = next;
    try {
      await old.close();
    } catch (_) {
      /* Active pointer already committed. */
    }
  }

  Future<void> previousLibrary({required bool remove}) async {
    await _ready();
    final active = await _active(_libraries);
    if (active.previous == null) throw StateError('无旧库');
    final dir = Directory(p.join(_libraries.path, active.previous!));
    if (remove) {
      // Unlink the old library from the rollback menu before deleting files.
      final retired = await dir.rename(
        p.join(_libraries.path, 'export-${const Uuid().v4()}'),
      );
      try {
        await _writeOnce(_pointer(_libraries), {'current': active.current});
      } catch (_) {
        await retired.rename(dir.path);
        rethrow;
      }
      await _discardTemp(retired);
    } else {
      await _switch(dir);
    }
  }
}
