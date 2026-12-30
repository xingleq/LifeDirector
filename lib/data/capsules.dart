part of 'journal.dart';

DateTime letterDate(DateTime today, int months) {
  final end = DateTime.utc(today.year, today.month + months + 1, 0);
  return DateTime.utc(end.year, end.month, today.day.clamp(1, end.day));
}

class Letter {
  Letter._(QueryRow row)
    : id = row.read('id'),
      due = _dateField(row, 'due_day')!,
      sealed = _dateField(row, 'sealed_at')?.toLocal(),
      opened = _dateField(row, 'opened_at')?.toLocal(),
      deleted = row.readNullable<int>('deleted_at') != null;
  final String id;
  final DateTime due;
  final DateTime? sealed, opened;
  final bool deleted;
  bool ready(DateTime today) =>
      !deleted &&
      opened == null &&
      sealed != null &&
      _midnight(today) >= _midnight(due);
}

typedef LetterContent = ({
  Letter letter,
  String recipient,
  String body,
  List<MediaItem> media,
  int bytes,
  Entry? reply,
});
const _unread =
    'sealed_at IS NOT NULL AND opened_at IS NULL AND deleted_at IS NULL AND due_day<=?';

extension Letters on EntryRepository {
  Future<List<Letter>> letters({bool trash = false}) async =>
      (await _db
              .customSelect(
                'SELECT id,due_day,sealed_at,opened_at,deleted_at FROM capsules WHERE deleted_at IS ${trash ? "NOT" : ""} NULL ORDER BY updated_at DESC,id',
              )
              .get())
          .map(Letter._)
          .toList();

  Future<bool> dueLetter(DateTime today) async {
    if (hasStorage) {
      final file = File(p.join(_home.path, 'letter-snooze'));
      try {
        if (await file.exists() &&
            await file.readAsString() == '${_midnight(today)}') {
          return false;
        }
      } on FileSystemException {
        // An optional local preference must not prevent opening the timeline.
      } on FormatException {
        // A malformed dismissal is ignored.
      }
    }
    return await _db
            .customSelect(
              'SELECT 1 FROM capsules WHERE $_unread LIMIT 1',
              variables: [Variable(_midnight(today))],
            )
            .getSingleOrNull() !=
        null;
  }

  Future<void> dismissLetter(DateTime today) async {
    if (hasStorage) {
      await _writeOnce(
        File(p.join(_home.path, 'letter-snooze')),
        _midnight(today),
      );
    }
  }

  Future<String> writeLetter(
    String recipient,
    String body,
    DateTime due, {
    String? id,
  }) async {
    final key = id ?? const Uuid().v4();
    final values = [
      Variable(recipient),
      Variable(body),
      Variable(_midnight(due)),
      Variable(DateTime.now().millisecondsSinceEpoch),
      Variable(key),
    ];
    if (id == null) {
      await _db.customInsert(
        'INSERT INTO capsules(recipient,body,due_day,updated_at,id) VALUES(?,?,?,?,?)',
        variables: values,
      );
    } else {
      final n = await _db.customUpdate(
        'UPDATE capsules SET recipient=?,body=?,due_day=?,updated_at=? WHERE id=? AND deleted_at IS NULL AND sealed_at IS NULL',
        variables: values,
      );
      if (n != 1) throw StateError('草稿不可用');
    }
    return key;
  }

  Future<void> sealLetter(String id, DateTime today) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final n = await _db.customUpdate(
      """UPDATE capsules SET sealed_at=?,updated_at=? WHERE id=? AND deleted_at IS NULL
   AND sealed_at IS NULL AND due_day>? AND (length(trim(body,char(9)||char(10)||char(13)||' '))>0 OR EXISTS(
   SELECT 1 FROM capsule_assets WHERE capsule_id=capsules.id))""",
      variables: [
        Variable(now),
        Variable(now),
        Variable(id),
        Variable(_midnight(today)),
      ],
    );
    if (n != 1) throw StateError('请写下内容并选择未来的日期');
  }

  Future<void> openLetter(String id, DateTime today) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final n = await _db.customUpdate(
      'UPDATE capsules SET opened_at=?,updated_at=? WHERE id=? AND $_unread',
      variables: [
        Variable(now),
        Variable(now),
        Variable(id),
        Variable(_midnight(today)),
      ],
    );
    if (n != 1) throw StateError('还未到拆信日');
  }

  // Even a due letter has no accessible body until explicitly opened.
  Future<LetterContent> letterContent(String id) => _db.transaction(() async {
    final args = [Variable(id)];
    final r = await _db
        .customSelect(
          'SELECT * FROM capsules WHERE id=? AND deleted_at IS NULL AND (sealed_at IS NULL OR opened_at IS NOT NULL)',
          variables: args,
        )
        .getSingleOrNull();
    if (r == null) throw StateError('信件不可读');
    final rows = await _db
        .customSelect(
          'SELECT * FROM capsule_assets WHERE capsule_id=? ORDER BY position',
          variables: args,
        )
        .get();
    final reply = r.readNullable<String>('reply_id');
    return (
      letter: Letter._(r),
      recipient: r.read<String>('recipient'),
      body: r.read<String>('body'),
      media: [
        for (final asset in rows)
          MediaItem(
            asset.read('id'),
            _file(asset.read('relative_path')),
            asset.read<String>('kind') == 'audio',
            asset.readNullable('duration_ms'),
          ),
      ],
      bytes: rows.fold<int>(0, (n, a) => n + a.read<int>('byte_size')),
      reply: reply == null ? null : await getEntry(reply),
    );
  });
  Future<void> replyLetter(
    String id,
    String entry,
  ) => _db.transaction(() async {
    await _publicEntry(entry);
    final n = await _db.customUpdate(
      'UPDATE capsules SET reply_id=? WHERE id=? AND opened_at IS NOT NULL AND deleted_at IS NULL',
      variables: [Variable(entry), Variable(id)],
    );
    if (n != 1) throw StateError('请先拆信');
  });

  Future<void> _insertLetterAsset(
    String letter,
    String id,
    String path,
    String kind,
    int size,
    String hash,
    int? duration,
  ) => _db.customStatement(
    '''INSERT INTO capsule_assets(capsule_id,id,relative_path,kind,byte_size,sha256,duration_ms,position)
 SELECT ?,?,?,?,?,?,?,coalesce(max(position),-1)+1 FROM capsule_assets WHERE capsule_id=?''',
    [letter, id, path, kind, size, hash, duration, letter],
  );

  Future<void> excerpt(
    String letter,
    String entry,
    Set<String> assets, {
    required bool text,
  }) async {
    final note = await getEntry(entry);
    if (note == null) throw StateError('手记不可用');
    final rows = await _db
        .customSelect(
          """SELECT m.* FROM media_assets m JOIN public_entries e ON e.id=m.entry_id
    WHERE e.id=? AND e.deleted_at IS NULL AND m.removed_at IS NULL AND m.kind IN ('audio','photo') ORDER BY m.position""",
          variables: [Variable(entry)],
        )
        .get();
    final selected = rows
        .where((r) => assets.contains(r.read<String>('id')))
        .toList();
    if (selected.length != assets.length) throw StateError('素材已变化');
    final files = [
      for (final r in selected)
        (
          row: r,
          key: const Uuid().v4(),
          ext: p.extension(r.read<String>('relative_path')),
        ),
    ];
    if (files.isNotEmpty) {
      await ensureSpace(
        selected.fold<int>(0, (n, r) => n + r.read<int>('byte_size')),
      );
    }
    // A purge marker cleans interrupted copies on startup, but skips committed files.
    File? marker;
    if (files.isNotEmpty) {
      await _pending.create(recursive: true);
      marker = File(p.join(_pending.path, '${const Uuid().v4()}.json'));
      await _writeOnce(marker, [
        for (final f in files) 'media/${f.key}${f.ext}',
      ]);
    }
    try {
      for (final f in files) {
        final copy = await _copyInBackground(
          _file(f.row.read('relative_path')).path,
          _file('media/${f.key}${f.ext}').path,
        );
        if (copy.size != f.row.read<int>('byte_size') ||
            copy.digest != f.row.read<String>('sha256')) {
          throw const FormatException('素材校验失败');
        }
      }
      await _db.transaction(() async {
        final current = await getEntry(entry);
        if (current == null ||
            !current.media.map((m) => m.id).toSet().containsAll(assets)) {
          throw StateError('来源已变化');
        }
        final draft = await letterContent(letter);
        if (draft.letter.sealed != null) throw StateError('已封存');
        if (text) {
          final body = [
            draft.body,
            current.note.title,
            current.note.body,
          ].where((s) => s.trim().isNotEmpty).join('\n\n');
          await writeLetter(
            draft.recipient,
            body,
            draft.letter.due,
            id: letter,
          );
        }
        for (final f in files) {
          await _insertLetterAsset(
            letter,
            f.key,
            'media/${f.key}${f.ext}',
            f.row.read('kind'),
            f.row.read('byte_size'),
            f.row.read('sha256'),
            f.row.readNullable('duration_ms'),
          );
        }
      });
    } finally {
      if (marker != null) await _finishPurge(marker);
    }
  }

  Future<void> trashLetter(String id, bool trash) => _db.customStatement(
    'UPDATE capsules SET deleted_at=? WHERE id=?',
    [trash ? DateTime.now().millisecondsSinceEpoch : null, id],
  );
  Future<void> removeLetterAsset(String id, String asset) =>
      _removeLetterFiles(id, asset);
  Future<void> purgeLetter(String id) => _removeLetterFiles(id, null);
  Future<void> _removeLetterFiles(String id, String? asset) async {
    final args = [Variable(id), if (asset != null) Variable(asset)];
    final paths = await _db
        .customSelect(
          'SELECT relative_path FROM capsule_assets WHERE capsule_id=? ${asset == null ? "" : "AND id=?"}',
          variables: args,
        )
        .get();
    final marker = paths.isEmpty ? null : await _markPurge(paths);
    try {
      final n = await _db.customUpdate(
        asset == null
            ? 'DELETE FROM capsules WHERE id=? AND deleted_at IS NOT NULL'
            : 'DELETE FROM capsule_assets WHERE capsule_id=? AND id=? AND capsule_id IN (SELECT id FROM capsules WHERE sealed_at IS NULL AND deleted_at IS NULL)',
        variables: args,
      );
      if (n != 1) throw StateError('信件状态已变化');
    } finally {
      if (marker != null) await _finishPurge(marker);
    }
  }
}
