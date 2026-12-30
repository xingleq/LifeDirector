part of 'journal.dart';

final _libraryName = RegExp(r'^(main|restore-[0-9a-f-]{36})$');
final _scratchName = RegExp(r'^(incoming|snapshot|retired)-[0-9a-f-]{36}$');

Future<Directory> libraryRoot() async {
  final root = await _storage.invokeMethod<String>('noBackupDirectory');
  if (root == null || root.isEmpty) throw StateError('无法读取应用目录');
  return Directory(p.join(root, 'libraries'));
}

File _pointer(Directory root) => File(p.join(root.parent.path, 'active'));
File _database(Directory root, String name) =>
    File(p.join(root.path, name, 'life.db'));

Future<bool> _plainFile(File file) async =>
    await FileSystemEntity.type(file.parent.path, followLinks: false) ==
        FileSystemEntityType.directory &&
    await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file &&
    await file.length() > 0;

Future<List<String>> _names(Directory root) async {
  if (!await root.exists()) return [];
  return root
      .list(followLinks: false)
      .map((entity) => p.basename(entity.path))
      .where(_libraryName.hasMatch)
      .toList();
}

typedef _Selection = ({String current, String? previous});
Future<_Selection> _active(Directory root) async {
  final file = _pointer(root);
  if (!await file.exists()) {
    if ((await _names(root)).any((name) => name != 'main')) {
      throw StateError('请先核对资料库');
    }
    return (current: 'main', previous: null);
  }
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
  final marker = _pointer(libraries);
  if (!await marker.exists()) {
    final names = await _names(libraries);
    if (names.isEmpty) {
      // A failed legacy export or interrupted retirement may still contain data.
      if (await libraries.exists() &&
          await libraries
              .list(followLinks: false)
              .any((e) => !_scratchName.hasMatch(p.basename(e.path)))) {
        throw StateError('发现待核对的目录');
      }
      return _database(libraries, 'main');
    }
    if (names.length != 1) throw StateError('请核对多个资料库');
    final file = _database(libraries, names.single);
    if (!await _plainFile(file)) throw StateError('资料库不完整');
    if (names.single != 'main') {
      // Never auto-open a partially extracted legacy restore.
      if (await _inspectLibrary(file) == null) throw StateError('请核对资料库');
      if (clean) await _writeOnce(marker, {'current': names.single});
    }
    return file;
  }
  final selection = await _active(libraries);
  final current = _database(libraries, selection.current);
  if (!await _plainFile(current)) throw StateError('当前资料库不存在');
  // Renaming a confirmed deletion is the commit point. A crash before
  // rewriting the pointer must not block future restores (including V0.5).
  if (clean &&
      selection.previous != null &&
      await FileSystemEntity.type(
            p.join(libraries.path, selection.previous!),
            followLinks: false,
          ) ==
          FileSystemEntityType.notFound) {
    await _writeOnce(marker, {'current': selection.current});
  }
  return current;
}

Future<void> _discardTemp(Directory dir) async {
  if (!_scratchName.hasMatch(p.basename(dir.path))) throw StateError('禁止清理资料库');
  try {
    await dir.delete(recursive: true);
  } on FileSystemException {
    // Retried after the next successful startup.
  }
}

Future<void> _cleanScratch(Directory root) async {
  try {
    await for (final item in root.list(followLinks: false)) {
      if (item is Directory && _scratchName.hasMatch(p.basename(item.path))) {
        await _discardTemp(item);
      }
    }
  } on FileSystemException {
    // Startup can proceed without reclaiming temporary space.
  }
}

class LocalLibrary {
  const LocalLibrary(this.name, this.count, this.drafts, this.latest);
  final String name;
  final int count, drafts;
  final DateTime? latest;
}

Future<LocalLibrary?> _inspectLibrary(File file) async {
  if (!await _plainFile(file) ||
      await File(p.join(file.parent.path, 'manifest.json')).exists()) {
    return null;
  }
  final path = file.path;
  return Isolate.run(() {
    try {
      final db = sql.sqlite3.open(path, mode: sql.OpenMode.readOnly);
      try {
        db.execute('PRAGMA trusted_schema=OFF');
        Object? value(String q) => db.select(q).single.values.first;
        final version = value('PRAGMA user_version');
        if (!const {1, 2, _version}.contains(version) ||
            value('PRAGMA integrity_check') != 'ok' ||
            db.select('PRAGMA foreign_key_check').isNotEmpty ||
            value('SELECT library_id FROM library_info') == null) {
          return null;
        }
        for (final row in db.select(
          'SELECT relative_path,byte_size FROM ${version == 3 ? "library_files" : "media_assets"}',
        )) {
          final relative = row['relative_path'] as String;
          if (!RegExp(
                r'^media/[a-f0-9-]{36}\.[a-z0-9]{1,8}$',
              ).hasMatch(relative) ||
              File(p.join(p.dirname(path), relative)).lengthSync() !=
                  row['byte_size']) {
            return null;
          }
        }
        final latest = value('SELECT max(occurred_at) FROM entries') as int?;
        return LocalLibrary(
          p.basename(p.dirname(path)),
          value('SELECT count(*) FROM entries') as int,
          value('SELECT count(*) FROM text_drafts') as int,
          latest == null ? null : DateTime.fromMillisecondsSinceEpoch(latest),
        );
      } finally {
        db.close();
      }
    } catch (_) {
      return null;
    }
  });
}

Future<List<LocalLibrary>> localLibraries(
  Directory root, {
  Set<String> excluding = const {},
}) async {
  final libraries = <LocalLibrary>[];
  for (final name in await _names(root)) {
    if (excluding.contains(name)) continue;
    final info = await _inspectLibrary(_database(root, name));
    if (info != null) libraries.add(info);
  }
  libraries.sort(
    (a, b) => (b.latest?.millisecondsSinceEpoch ?? 0).compareTo(
      a.latest?.millisecondsSinceEpoch ?? 0,
    ),
  );
  return libraries;
}

// Only used when no journal connection is open. Never overwrite another database.
Future<void> recoverLocalLibrary(Directory root, String name) async {
  if (!_libraryName.hasMatch(name) ||
      await _inspectLibrary(_database(root, name)) == null) {
    throw StateError('资料库不可用');
  }
  final db = await JournalDatabase.open(file: _database(root, name));
  try {
    await EntryRepository(db).list(limit: 1);
    await _writeOnce(_pointer(root), {'current': name});
  } finally {
    await db.close();
  }
}
