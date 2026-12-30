import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uuid/uuid.dart';

part 'media.dart';
part 'organization.dart';
part 'backup.dart';
part 'libraries.dart';
part 'browse.dart';
part 'statistics.dart';
part 'storage.dart';
part 'schema_v2.dart';
part 'schema_v3.dart';
part 'stories.dart';
part 'capsules.dart';
part 'moments.dart';
part 'album.dart';

/// The same versioned SQL is used by Android and the schema regression tests.
class JournalDatabase extends GeneratedDatabase {
  JournalDatabase(super.executor, this._schema, {this.directory});

  final Directory? directory;
  final String _schema;
  // Session history belongs to the open library, never to a restored one.
  final _recentStories = <String>[];

  static Future<JournalDatabase> open({File? file}) async {
    final startup = file == null;
    file ??= await activeFile(await libraryRoot(), clean: true);
    await file.parent.create(recursive: true);
    final schema = await rootBundle.loadString('docs/schema-v1.sql');
    final db = JournalDatabase(
      NativeDatabase.createInBackground(file),
      schema,
      directory: file.parent,
    );
    try {
      await db.customSelect('SELECT library_id FROM library_info').getSingle();
      if (startup) {
        final marker = _pointer(file.parent.parent);
        if (!await marker.exists()) {
          await _writeOnce(marker, {'current': p.basename(file.parent.path)});
        }
        await _cleanScratch(file.parent.parent);
      }
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  @override
  int get schemaVersion => _version;

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement(_schema);
      await customStatement(_upgradeV2);
      await customStatement(_upgradeV3);
    },
    onUpgrade: (_, from, to) async {
      if ((from != 1 && from != 2) || to != 3) {
        throw StateError('Unsupported schema $from → $to');
      }
      // Both steps are atomic even when a V1 library skips V2.
      await customStatement(
        from == 1
            ? _upgradeV2.replaceFirst(
                'COMMIT;',
                _upgradeV3.replaceFirst('BEGIN IMMEDIATE;', ''),
              )
            : _upgradeV3,
      );
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement(
        'INSERT OR IGNORE INTO library_info(singleton, library_id) VALUES (1, ?)',
        [const Uuid().v4()],
      );
    },
  );
}

class Note {
  const Note(this.title, this.body, this.occurredAt, this.offsetMinutes);

  factory Note.at(DateTime time, {String title = '', String body = ''}) => Note(
    title,
    body,
    time.millisecondsSinceEpoch,
    time.timeZoneOffset.inMinutes,
  );

  factory Note.fromRow(QueryRow row) => Note(
    row.read('title'),
    row.read('body'),
    row.read('occurred_at'),
    row.read('offset_minutes'),
  );

  final String title;
  final String body;
  final int occurredAt;
  final int offsetMinutes;
  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;

  // UTC components here represent the original local calendar, even after travel.
  DateTime get wallTime => DateTime.fromMillisecondsSinceEpoch(
    occurredAt,
    isUtc: true,
  ).add(Duration(minutes: offsetMinutes));
}

class Entry {
  Entry.fromRow(
    QueryRow row,
    this.media, {
    this.category,
    this.tags = const [],
    this.hasRemoved = false,
    this.traits = const Traits(),
  }) : id = row.read('id'),
       note = Note.fromRow(row),
       favorite = row.read<int>('favorite') == 1,
       firstTime = row.read<int>('first_time') == 1,
       private = row.read<int>('is_private') == 1,
       hasDraft = row.read<int>('has_draft') != 0;

  final String id;
  final List<MediaItem> media;
  final Note note;
  final bool hasDraft;
  final Label? category;
  final List<Label> tags;
  final bool hasRemoved;
  final Traits traits;
  final bool favorite, firstTime, private;
  String get labels => [
    if (category != null) category!.name,
    for (final tag in tags) '#${tag.name}',
  ].join('  ');
}

class EntryRepository {
  EntryRepository(this._db);
  JournalDatabase _db;
  Future<void> close() => _db.close();

  Future<List<Entry>> _withMedia(List<QueryRow> rows) async {
    final items = <String, List<MediaItem>>{};
    final removed = <String>{};
    final moods = <String, List<Mood>>{}, states = <String, List<String>>{};
    final categories = <String, Label>{};
    final tags = <String, List<Label>>{};
    for (var start = 0; start < rows.length; start += 400) {
      final ids = rows
          .skip(start)
          .take(400)
          .map((r) => Variable(r.read<String>('id')))
          .toList();
      final slots = List.filled(ids.length, '?').join(',');
      final traits = await _db
          .customSelect(
            'SELECT * FROM entry_traits WHERE entry_id IN ($slots) ORDER BY position',
            variables: ids,
          )
          .get();
      for (final row in traits) {
        final id = row.read<String>('entry_id'), v = row.read<String>('value');
        if (row.read<String>('kind') == 'state') {
          (states[id] ??= []).add(v);
        } else {
          final mood = Mood.values.asNameMap()[v];
          if (mood != null) (moods[id] ??= []).add(mood);
        }
      }
      final labels = await _db
          .customSelect(
            '''
        SELECT e.id AS entry_id,c.id,c.name,1 AS category FROM entries e JOIN categories c ON e.category_id=c.id WHERE e.id IN ($slots)
        UNION ALL
        SELECT et.entry_id,t.id,t.name,0 FROM entry_tags et JOIN tags t ON t.id=et.tag_id WHERE et.entry_id IN ($slots) ORDER BY name
      ''',
            variables: [...ids, ...ids],
          )
          .get();
      for (final row in labels) {
        final key = row.read<String>('entry_id');
        if (row.read<int>('category') == 1) {
          categories[key] = _label(row);
        } else {
          (tags[key] ??= []).add(_label(row));
        }
      }
      final assets = await _db.customSelect('''
        SELECT * FROM media_assets WHERE entry_id IN ($slots)
        ORDER BY entry_id, position
      ''', variables: ids).get();
      for (final row in assets) {
        final key = row.read<String>('entry_id');
        if (row.readNullable<int>('removed_at') != null) {
          removed.add(key);
          continue;
        }
        (items[key] ??= []).add(
          MediaItem.fromRow(row, _file(row.read('relative_path'))),
        );
      }
    }
    return [
      for (final row in rows)
        Entry.fromRow(
          row,
          items[row.read<String>('id')] ?? const [],
          category: categories[row.read<String>('id')],
          tags: tags[row.read<String>('id')] ?? const [],
          traits: Traits(
            moods[row.read<String>('id')] ?? const [],
            states[row.read<String>('id')] ?? const [],
          ),
          hasRemoved: removed.contains(row.read<String>('id')),
        ),
    ];
  }

  Future<Entry?> getEntry(String id, {bool private = false}) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT e.*, EXISTS(SELECT 1 FROM text_drafts d WHERE d.entry_id=e.id) AS has_draft
      FROM entries e WHERE id=? AND deleted_at IS NULL AND is_private=${private ? 1 : 0}
    ''',
          variables: [Variable(id)],
        )
        .get();
    return (await _withMedia(rows)).firstOrNull;
  }

  Future<List<Entry>> list({
    bool trash = false,
    Collection? collection,
    String query = '',
    LabelFilter filter = const LabelFilter(),
    DateTime? day,
    DateTime? from,
    DateTime? through,
    Entry? after,
    int limit = 40,
  }) async {
    final term = query.trim();
    final rows = await _db
        .customSelect(
          '''
      SELECT e.*, EXISTS(SELECT 1 FROM text_drafts d WHERE d.entry_id=e.id) AS has_draft
      FROM entries e
      WHERE e.deleted_at IS ${trash ? 'NOT NULL' : 'NULL'}
      AND e.is_private=${collection == Collection.private ? 1 : 0}
      ${collection == Collection.favorites ? 'AND e.favorite=1' : ''}
      ${collection == Collection.firsts ? 'AND e.first_time=1' : ''}
      ${day == null ? '' : 'AND $_wall >= ? AND $_wall < ?'}
      ${from == null ? '' : 'AND $_wall>=?'}
      ${through == null ? '' : 'AND $_wall<?'}
      ${filter.category == null ? '' : 'AND category_id=?'}
      ${filter.tags.isEmpty ? '' : 'AND (SELECT count(*) FROM entry_tags et WHERE et.entry_id=e.id AND et.tag_id IN (${List.filled(filter.tags.length, "?").join(",")}))=?'}
      ${term.isEmpty ? '' : 'AND (instr(lower(title), lower(?)) OR instr(lower(body), lower(?)) OR EXISTS(SELECT 1 FROM categories WHERE id=e.category_id AND instr(lower(name),lower(?))) OR EXISTS(SELECT 1 FROM entry_tags et JOIN tags t ON t.id=et.tag_id WHERE et.entry_id=e.id AND instr(lower(t.name),lower(?))))'}
      ${after == null ? '' : 'AND (occurred_at, id) < (?, ?)'}
      ORDER BY occurred_at DESC, id DESC LIMIT ?
    ''',
          variables: [
            if (day != null) ...[
              Variable(_midnight(day)),
              Variable(_midnight(day) + _dayMs),
            ],
            if (from != null) Variable(_midnight(from)),
            if (through != null) Variable(_midnight(through) + _dayMs),
            if (filter.category != null) Variable(filter.category!.id),
            if (filter.tags.isNotEmpty) ...[
              for (final t in filter.tags) Variable(t.id),
              Variable(filter.tags.length),
            ],
            if (term.isNotEmpty) ...List.filled(4, Variable(term)),
            if (after != null) ...[
              Variable(after.note.occurredAt),
              Variable(after.id),
            ],
            Variable(limit),
          ],
        )
        .get();
    return _withMedia(rows);
  }

  Future<Note?> draft(String? id) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM text_drafts WHERE slot = ?',
          variables: [Variable(id ?? 'new')],
        )
        .getSingleOrNull();
    return row == null ? null : Note.fromRow(row);
  }

  Future<void> writeDraft(String? id, Note? note) {
    if (note == null || (id == null && note.isEmpty)) {
      return _db.customStatement('DELETE FROM text_drafts WHERE slot = ?', [
        id ?? 'new',
      ]);
    }
    return _db.customStatement(
      '''
      INSERT INTO text_drafts(slot, entry_id, title, body, occurred_at, offset_minutes)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(slot) DO UPDATE SET title=excluded.title, body=excluded.body,
        occurred_at=excluded.occurred_at, offset_minutes=excluded.offset_minutes
    ''',
      [
        id ?? 'new',
        id,
        note.title,
        note.body,
        note.occurredAt,
        note.offsetMinutes,
      ],
    );
  }

  Future<String> save(
    Note note, {
    String? id,
    Traits? traits,
    Future<void> Function(String)? associate,
  }) async {
    if (note.isEmpty && (id == null || !await _hasMedia(id))) {
      throw ArgumentError('请输入标题或正文');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = id ?? const Uuid().v4();
    final values = [
      Variable(note.title.trim()),
      Variable(note.body.trim()),
      Variable(note.occurredAt),
      Variable(note.offsetMinutes),
      Variable(now),
    ];
    await _db.transaction(() async {
      if (id == null) {
        await _db.customInsert(
          '''
          INSERT INTO entries(title, body, occurred_at, offset_minutes, updated_at, created_at, id)
          VALUES (?, ?, ?, ?, ?, ?, ?)
        ''',
          variables: [...values, Variable(now), Variable(key)],
        );
      } else {
        final count = await _db.customUpdate(
          '''
          UPDATE entries SET title=?, body=?, occurred_at=?, offset_minutes=?, updated_at=?
          WHERE id=? AND deleted_at IS NULL
        ''',
          variables: [...values, Variable(id)],
        );
        if (count != 1) throw StateError('记录已移除');
      }
      if (traits != null) await _replaceTraits(key, traits);
      await associate?.call(key);
      await writeDraft(id, null);
    });
    return key;
  }

  Future<void> setTrashed(String id, bool trashed) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final count = await _db.customUpdate(
      '''
      UPDATE entries SET deleted_at=?, updated_at=? WHERE id=?
      AND deleted_at IS ${trashed ? 'NULL' : 'NOT NULL'}
    ''',
      variables: [
        Variable<int>(trashed ? now : null),
        Variable(now),
        Variable(id),
      ],
    );
    if (count != 1) throw StateError('记录状态已改变');
  }

  Future<void> purge(String id) async {
    final paths = await _db
        .customSelect(
          'SELECT relative_path FROM media_assets WHERE entry_id=?',
          variables: [Variable(id)],
        )
        .get();
    final marker = paths.isEmpty ? null : await _markPurge(paths);
    await _db.transaction(() async {
      await _db.customUpdate(
        'DELETE FROM media_assets WHERE entry_id=?',
        variables: [Variable(id)],
      );
      final count = await _db.customUpdate(
        'DELETE FROM entries WHERE id=? AND deleted_at IS NOT NULL',
        variables: [Variable(id)],
      );
      if (count != 1) throw StateError('只能清除回收站中的记录');
    });
    if (marker != null) await _finishPurge(marker);
  }
}
