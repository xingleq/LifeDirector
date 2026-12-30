part of 'journal.dart';

const _storage = MethodChannel('app.lifedirector.mobile/storage');
const _picker = MethodChannel('app.lifedirector.mobile/backup');

const _draftQuery =
    'SELECT slot,occurred_at,offset_minutes,title,body FROM text_drafts ORDER BY slot';
String _draftDigest(Iterable<Map<String, dynamic>> rows) => sha256
    .convert(
      utf8.encode(
        jsonEncode(
          rows
              .map(
                (r) => [
                  r['slot'],
                  r['occurred_at'],
                  r['offset_minutes'],
                  r['title'],
                  r['body'],
                ],
              )
              .toList(),
        ),
      ),
    )
    .toString();

class BackupInfo {
  BackupInfo(this.manifest, this._drafts);
  final String _drafts;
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
    final version = scalar('PRAGMA user_version');
    // Authenticate the old snapshot as-is. Only the confirmed local copy
    // goes through JournalDatabase.open and is migrated before switching.
    if (version == 3 || restoring && version == 2) {
      expected.execute(_upgradeV2);
      if (version == 3) expected.execute(_upgradeV3);
    } else if (!restoring || version != 1) {
      throw const FormatException('不支持的数据库版本');
    }
    if (jsonEncode(db.select(objects).map((r) => Map.of(r)).toList()) !=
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
    final paths = <String>{};
    for (final row in db.select(
      'SELECT id,relative_path,byte_size,sha256 FROM ${version == 3 ? "library_files" : "media_assets"} ORDER BY relative_path',
    )) {
      final path = row['relative_path'] as String;
      if (!paths.add(path) ||
          !path.startsWith('media/${row['id']}.') ||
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
      'schema': version,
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
    return BackupInfo(info, _draftDigest(db.select(_draftQuery)));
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
  const BackupStatus(
    this.bytes,
    this.last,
    this.changes,
    this.hasPrevious,
    this.draftsChanged,
  );
  final bool draftsChanged;
  final int bytes;
  final DateTime? last;
  final Map<String, int> changes;
  final bool hasPrevious;
  bool reminderDue(DateTime today, int days) {
    if (days <= 0 || (!draftsChanged && changes.isEmpty)) return false;
    final verified = last;
    if (verified == null) return true;
    DateTime date(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    return date(today).difference(date(verified)).inDays >= days;
  }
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
          'SELECT coalesce(sum(byte_size),0) AS bytes FROM library_files',
        )
        .getSingle();
    final drafts = await _db.customSelect(_draftQuery).get();
    return BackupStatus(
      bytes.read<int>('bytes'),
      state == null ? null : DateTime.fromMillisecondsSinceEpoch(state['time']),
      {
        for (final r in rows)
          "${r.read<String>('entity_type')}.${r.read<String>('operation')}": r
              .read<int>('n'),
      },
      (await _active(_libraries)).previous != null,
      state?['drafts'] == null
          ? drafts.isNotEmpty
          : state['drafts'] != _draftDigest(drafts.map((row) => row.data)),
    );
  }

  Future<void> _ready() async {
    if (await pendingCapture() != null) throw StateError('请先处理尚未保存的素材');
  }

  // All files stay in place. Include drafts' parent entries, trash and removed assets.
  Future<({int total, int missing, int damaged})> checkLibrary({
    void Function(int, int)? progress,
    bool Function()? cancelled,
  }) async {
    await _ready();
    final check = await _db.customSelect('PRAGMA integrity_check').get();
    if (check.length != 1 ||
        check.single.data.values.first != 'ok' ||
        (await _db.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
      throw const FormatException('数据库完整性检查失败');
    }
    final files = await _db
        .customSelect(
          'SELECT relative_path,byte_size,sha256 FROM library_files ORDER BY id',
        )
        .get();
    var missing = 0, damaged = 0, done = 0;
    for (final row in files) {
      if (cancelled?.call() == true) throw const CheckCancelled();
      final file = _file(row.read<String>('relative_path'));
      try {
        if (!await file.exists()) {
          missing++;
        } else if (await file.length() != row.read<int>('byte_size') ||
            await _fileHash(file, cancelled) != row.read<String>('sha256')) {
          damaged++;
        }
      } on FileSystemException {
        damaged++;
      }
      progress?.call(++done, files.length);
    }
    return (total: files.length, missing: missing, damaged: damaged);
  }

  Future<BackupInfo?> exportBackup(
    String password, {
    void Function(String)? progress,
  }) async {
    await _ready();
    if (password.isEmpty) throw ArgumentError('请输入密码');
    await ensureSpace(await File(p.join(_home.path, 'life.db')).length());
    final uri = await _picker.invokeMethod<String>('choose', {
      'name': 'LifeDirector-${DateTime.now().millisecondsSinceEpoch}.tar.age',
    });
    if (uri == null) return null;
    final temp = await Directory(
      p.join(_libraries.path, 'snapshot-${const Uuid().v4()}'),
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
        'drafts': info._drafts,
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
    if (!await _pointer(_libraries).exists() &&
        p.basename(_home.path) == 'main') {
      await _writeOnce(_pointer(_libraries), {'current': 'main'});
    }
    return _importBackup(_libraries, password, confirm, _switch, progress);
  }

  Future<List<LocalLibrary>> otherLibraries() async {
    final active = await _active(_libraries);
    return localLibraries(
      _libraries,
      excluding: {active.current, ?active.previous},
    );
  }

  Future<void> openOtherLibrary(String name) async {
    await _ready();
    final active = await _active(_libraries);
    if (active.previous != null ||
        name == active.current ||
        !_libraryName.hasMatch(name) ||
        await _inspectLibrary(_database(_libraries, name)) == null) {
      throw StateError('无法切换资料库');
    }
    await _switch(Directory(p.join(_libraries.path, name)));
  }

  Future<void> _switch(Directory dir) async {
    final file = File(p.join(dir.path, 'life.db'));
    if (!await _plainFile(file)) throw StateError('资料库不存在');
    if ((await _active(_libraries)).current != p.basename(_home.path)) {
      throw StateError('当前资料库已变化');
    }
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
    if (active.current != p.basename(_home.path) ||
        !await _plainFile(_database(_libraries, active.current))) {
      throw StateError('当前资料库已变化');
    }
    if (active.previous == null) {
      if (remove) return;
      throw StateError('无旧库');
    }
    final dir = Directory(p.join(_libraries.path, active.previous!));
    if (remove) {
      // Only the user-confirmed directory can enter the retired namespace.
      // Retry also works if an earlier rename succeeded before interruption.
      final type = await FileSystemEntity.type(dir.path, followLinks: false);
      Directory? retired;
      if (type == FileSystemEntityType.directory) {
        retired = await dir.rename(
          p.join(_libraries.path, 'retired-${const Uuid().v4()}'),
        );
      } else if (type != FileSystemEntityType.notFound) {
        throw StateError('旧库路径异常');
      }
      await _writeOnce(_pointer(_libraries), {'current': active.current});
      if (retired != null) await _discardTemp(retired);
    } else {
      await _switch(dir);
    }
  }
}

class CheckCancelled implements Exception {
  const CheckCancelled();
}

Future<String> _fileHash(File file, bool Function()? cancelled) async {
  // Check between blocks, including within a single long video.
  final blocks = file.openRead().map((block) {
    if (cancelled?.call() == true) throw const CheckCancelled();
    return block;
  });
  return (await sha256.bind(blocks).single).toString();
}

Future<bool> recoverBackup(
  Directory root,
  String password,
  Future<bool> Function(BackupInfo) confirm, {
  void Function(String)? progress,
}) => _importBackup(
  root,
  password,
  confirm,
  (dir) => recoverLocalLibrary(root, p.basename(dir.path)),
  progress,
);

Future<bool> _importBackup(
  Directory root,
  String password,
  Future<bool> Function(BackupInfo) confirm,
  Future<void> Function(Directory) activate,
  void Function(String)? progress,
) async {
  if (password.isEmpty) throw ArgumentError('请输入密码');
  final uri = await _picker.invokeMethod<String>('choose');
  if (uri == null) return false;
  final id = const Uuid().v4();
  final stage = await Directory(
    p.join(root.path, 'incoming-$id'),
  ).create(recursive: true);
  try {
    progress?.call('正在解密并核对全部附件…');
    await _storage.invokeMethod<void>('read', {
      'folder': stage.path,
      'uri': uri,
      'password': password,
    });
    progress?.call('正在校验数据库和文件清单…');
    final schema = await rootBundle.loadString('docs/schema-v1.sql');
    final info = await _inspectSnapshot(stage.path, schema, true);
    if (!await confirm(info)) return false;
    progress?.call('正在切换资料库…');
    await File(p.join(stage.path, 'manifest.json')).delete();
    // From this point the directory is a verified, confirmed candidate.
    // Even a failed pointer update must not delete it or the old library.
    final ready = await stage.rename(p.join(root.path, 'restore-$id'));
    await activate(ready);
    return true;
  } finally {
    if (await stage.exists()) await _discardTemp(stage);
  }
}
