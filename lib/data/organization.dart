part of 'journal.dart';

typedef Label = ({String id, String name});
Label _label(QueryRow row) =>
    (id: row.read<String>('id'), name: row.read<String>('name'));

enum LabelKind {
  category('categories', '分类'),
  tag('tags', '标签');

  const LabelKind(this.table, this.title);
  final String table, title;
}

class LabelFilter {
  const LabelFilter({this.category, this.tags = const []});
  final Label? category;
  final List<Label> tags;
  bool get active => category != null || tags.isNotEmpty;
  String get summary => [
    if (category != null) category!.name,
    for (final tag in tags) '#${tag.name}',
  ].join('  ');
}

extension Organization on EntryRepository {
  Future<List<Label>> labels(LabelKind kind, {bool private = false}) async {
    final uses = kind == LabelKind.category
        ? 'SELECT 1 FROM public_entries e WHERE e.category_id=l.id'
        : 'SELECT 1 FROM entry_tags t JOIN public_entries e ON t.entry_id=e.id WHERE t.tag_id=l.id';
    final where = private ? '' : 'WHERE l.private_use=0 OR EXISTS ($uses)';
    return (await _db
            .customSelect(
              'SELECT * FROM ${kind.table} l $where ORDER BY name COLLATE NOCASE',
            )
            .get())
        .map(_label)
        .toList();
  }

  Future<Label> saveLabel(
    LabelKind kind,
    String value, {
    String? id,
    bool private = false,
  }) async {
    final name = value.trim();
    if (name.isEmpty || name.length > 64) {
      throw ArgumentError('名称需为 1 至 64 个字符');
    }
    final key = id ?? const Uuid().v4();
    if (id == null) {
      await _db.customStatement(
        'INSERT INTO ${kind.table}(id,name,private_use) VALUES (?,?,?)',
        [key, name, private ? 1 : 0],
      );
    } else {
      await _db.customStatement('UPDATE ${kind.table} SET name=? WHERE id=?', [
        name,
        key,
      ]);
    }
    return (id: key, name: name);
  }

  Future<void> deleteLabel(LabelKind kind, String id) =>
      _db.customStatement('DELETE FROM ${kind.table} WHERE id=?', [id]);

  Future<void> organize(
    String id,
    LabelFilter selection,
  ) => _db.transaction(() async {
    final changed = await _db.customUpdate(
      'UPDATE entries SET category_id=?, updated_at=? WHERE id=? AND deleted_at IS NULL',
      variables: [
        Variable<String>(selection.category?.id),
        Variable(DateTime.now().millisecondsSinceEpoch),
        Variable(id),
      ],
    );
    if (changed != 1) throw StateError('记录不存在');
    await _db.customStatement('DELETE FROM entry_tags WHERE entry_id=?', [id]);
    for (final t in selection.tags.map((t) => t.id).toSet()) {
      await _db.customStatement('INSERT INTO entry_tags VALUES (?,?)', [id, t]);
    }
  });

  Future<List<MediaItem>> attachments(String entry) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM media_assets WHERE entry_id=? ORDER BY removed_at IS NOT NULL,position',
          variables: [Variable(entry)],
        )
        .get();
    return [
      for (final r in rows)
        MediaItem.fromRow(r, _file(r.read('relative_path'))),
    ];
  }

  Future<void> _touch(String entry) async {
    final count = await _db.customUpdate(
      'UPDATE entries SET updated_at=? WHERE id=? AND deleted_at IS NULL',
      variables: [
        Variable(DateTime.now().millisecondsSinceEpoch),
        Variable(entry),
      ],
    );
    if (count != 1) throw StateError('记录已移除');
  }

  Future<void> setRemoved(
    String entry,
    String id,
    bool remove,
  ) => _db.transaction(() async {
    await _touch(entry);
    final count = await _db.customUpdate(
      'UPDATE media_assets SET removed_at=? WHERE entry_id=? AND id=? AND removed_at IS ${remove ? "NULL" : "NOT NULL"}',
      variables: [
        Variable<int>(remove ? DateTime.now().millisecondsSinceEpoch : null),
        Variable(entry),
        Variable(id),
      ],
    );
    if (count != 1) throw StateError('附件状态已改变');
    if (remove && !await _hasMedia(entry)) {
      final row = await _db
          .customSelect(
            'SELECT * FROM entries WHERE id=?',
            variables: [Variable(entry)],
          )
          .getSingle();
      if (Note.fromRow(row).isEmpty) {
        throw StateError('请先添加文字或其他素材，或将整条记录移入回收站');
      }
    }
  });
  Future<void> moveAttachment(
    String entry,
    String id,
    int step,
  ) => _db.transaction(() async {
    if (step.abs() != 1) throw ArgumentError.value(step);
    final rows = await _db
        .customSelect(
          'SELECT id,position FROM media_assets WHERE entry_id=? AND removed_at IS NULL ORDER BY position',
          variables: [Variable(entry)],
        )
        .get();
    final index = rows.indexWhere((r) => r.read<String>('id') == id);
    final next = index + step;
    if (index < 0 || next < 0 || next >= rows.length) {
      throw StateError('附件顺序已改变');
    }
    await _touch(entry);
    final other = rows[next].read<String>('id');
    await _db.customStatement(
      'UPDATE media_assets SET position=(SELECT max(position)+1 FROM media_assets WHERE entry_id=?) WHERE id=?',
      [entry, id],
    );
    await _db.customStatement('UPDATE media_assets SET position=? WHERE id=?', [
      rows[index].read<int>('position'),
      other,
    ]);
    await _db.customStatement('UPDATE media_assets SET position=? WHERE id=?', [
      rows[next].read<int>('position'),
      id,
    ]);
  });
  Future<void> purgeAttachment(String entry, String id) async {
    final args = [Variable(entry), Variable(id)];
    const where = 'entry_id=? AND id=? AND removed_at IS NOT NULL';
    final path = await _db
        .customSelect(
          'SELECT relative_path FROM media_assets WHERE $where',
          variables: args,
        )
        .getSingle();
    final marker = await _markPurge([path]);
    await _db.transaction(() async {
      await _touch(entry);
      final count = await _db.customUpdate(
        'DELETE FROM media_assets WHERE $where',
        variables: args,
      );
      if (count != 1) throw StateError('只能清除已移除的素材');
    });
    await _finishPurge(marker);
  }
}
