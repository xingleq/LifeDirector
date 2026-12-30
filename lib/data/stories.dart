part of 'journal.dart';

enum StoryKind {
  chapter('人生章节', '章节名'),
  person('重要的人', '称呼'),
  wish('人生愿望清单', '愿望');

  const StoryKind(this.label, this.field);
  final String label, field;
}

DateTime? _dateField(QueryRow r, String key) {
  final v = r.readNullable<int>(key);
  return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v, isUtc: true);
}

int? _dayValue(DateTime? d) => d == null ? null : _midnight(d);

class Story {
  Story._(QueryRow r)
    : id = r.read('id'),
      kind = StoryKind.values.byName(r.read('kind')),
      title = r.read('title'),
      intro = r.read('intro'),
      closing = r.read('closing'),
      start = _dateField(r, 'start_day'),
      end = _dateField(r, 'end_day'),
      finished = _dateField(r, 'finished_day'),
      paused = r.read<int>('paused') == 1,
      manual = r.read<int>('manual') == 1,
      coverId = r.readNullable('safe_cover'),
      count = r.read('n');
  final StoryKind kind;
  final String id, title, intro, closing;
  final String? coverId;
  final DateTime? start, end, finished;
  final bool paused, manual;
  final int count;
  String get status => switch (kind) {
    StoryKind.chapter => finished == null ? '进行中' : '已完结',
    StoryKind.person => intro.isEmpty ? '共同手记' : intro,
    StoryKind.wish =>
      finished != null
          ? '已实现'
          : paused
          ? '暂时搁置'
          : '想做',
  };
}

typedef StoryDetail = ({
  Story story,
  List<Entry> entries,
  Set<String> highlights,
  Set<String> voices,
  List<MediaItem> photos,
});
const _storySelect =
    '''SELECT s.*,(SELECT m.id FROM story_entries l JOIN suggested_entries e ON e.id=l.entry_id
 JOIN media_assets m ON m.entry_id=e.id WHERE l.story_id=s.id AND m.id=s.cover_id
 AND m.kind='photo' AND m.removed_at IS NULL AND e.deleted_at IS NULL) AS safe_cover,
 (SELECT count(*) FROM story_entries l JOIN public_entries e ON e.id=l.entry_id
 WHERE l.story_id=s.id AND e.deleted_at IS NULL) AS n FROM stories s''';

extension Stories on EntryRepository {
  void rememberStory(String id) {
    final history = _db._recentStories;
    history.remove(id);
    history.insert(0, id);
    if (history.length > 3) history.removeLast();
  }

  Future<List<Story>> recentStories() async {
    final ids = List.of(_db._recentStories);
    if (ids.isEmpty) return [];
    final rows = await _db
        .customSelect(
          '$_storySelect WHERE s.manual=0 AND s.id IN (${List.filled(ids.length, "?").join(",")})',
          variables: [for (final id in ids) Variable(id)],
        )
        .get();
    final stories = {
      for (final row in rows) row.read<String>('id'): Story._(row),
    };
    return [for (final id in ids) ?stories[id]];
  }

  Future<List<Story>> stories([StoryKind? kind]) async =>
      (await _db
              .customSelect(
                '$_storySelect ${kind == null ? "" : "WHERE kind=?"} ORDER BY updated_at DESC,id',
                variables: [if (kind != null) Variable(kind.name)],
              )
              .get())
          .map(Story._)
          .toList();

  Future<String> saveStory(
    StoryKind kind,
    String title, {
    String? id,
    String intro = '',
    DateTime? start,
    DateTime? end,
    bool manual = false,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('请填写${kind.field}');
    if (kind == StoryKind.chapter &&
        start != null &&
        end != null &&
        _midnight(start) > _midnight(end)) {
      throw ArgumentError('结束日早于开始日');
    }
    final key = id ?? const Uuid().v4();
    final values = [
      title.trim(),
      intro.trim(),
      _dayValue(start ?? (kind == StoryKind.wish ? DateTime.now() : null)),
      _dayValue(end),
      manual ? 1 : 0,
      DateTime.now().millisecondsSinceEpoch,
      key,
      kind.name,
    ];
    if (id == null) {
      await _db.customStatement(
        'INSERT INTO stories(title,intro,start_day,end_day,manual,updated_at,id,kind) VALUES(?,?,?,?,?,?,?,?)',
        values,
      );
    } else {
      await _db.customStatement(
        'UPDATE stories SET title=?,intro=?,start_day=?,end_day=?,manual=?,updated_at=? WHERE id=? AND kind=?',
        values,
      );
    }
    return key;
  }

  Future<StoryDetail> storyDetail(String id) => _db.transaction(() async {
    final args = [Variable(id)];
    final story = Story._(
      await _db
          .customSelect('$_storySelect WHERE s.id=?', variables: args)
          .getSingle(),
    );
    final rows = await _db.customSelect('''SELECT e.*,l.highlight,
  EXISTS(SELECT 1 FROM text_drafts d WHERE d.entry_id=e.id) AS has_draft,
  EXISTS(SELECT 1 FROM suggested_entries a WHERE a.id=e.id) AS automatic
  FROM story_entries l JOIN public_entries e ON e.id=l.entry_id WHERE l.story_id=? AND e.deleted_at IS NULL
  ORDER BY e.occurred_at,e.id''', variables: args).get();
    final entries = await _withMedia(rows);
    final voices = await _db.customSelect(
      '''SELECT a.asset_id FROM person_audio a JOIN media_assets m ON m.id=a.asset_id JOIN public_entries e ON e.id=a.entry_id
   WHERE a.story_id=? AND e.deleted_at IS NULL AND m.removed_at IS NULL''',
      variables: args,
    ).get();
    return (
      story: story,
      entries: entries,
      highlights: {
        for (final r in rows)
          if (r.read<int>('highlight') == 1) r.read<String>('id'),
      },
      voices: {for (final v in voices) v.read<String>('asset_id')},
      photos: [
        for (final (i, e) in entries.indexed)
          if (rows[i].read<int>('automatic') == 1)
            ...e.media.where((m) => m.photo),
      ],
    );
  });

  Future<Set<String>> entryStories(String entry) async => {
    for (final r
        in await _db
            .customSelect(
              'SELECT story_id FROM story_entries JOIN public_entries ON id=entry_id WHERE entry_id=? AND deleted_at IS NULL',
              variables: [Variable(entry)],
            )
            .get())
      r.read<String>('story_id'),
  };

  Future<void> _publicEntry(String id) async {
    if (await _db
            .customSelect(
              'SELECT 1 FROM public_entries WHERE id=? AND deleted_at IS NULL',
              variables: [Variable(id)],
            )
            .getSingleOrNull() ==
        null) {
      throw StateError('手记不可用');
    }
  }

  Future<void> _link(String story, String entry) async {
    await _publicEntry(entry);
    await _db.customStatement(
      'INSERT INTO story_entries(story_id,entry_id) VALUES(?,?) ON CONFLICT DO NOTHING',
      [story, entry],
    );
  }

  Future<void> addEntries(String story, Iterable<String> entries) =>
      _db.transaction(() async {
        for (final id in entries) {
          await _link(story, id);
        }
      });

  Future<void> setEntryStories(String entry, Set<String> selected) =>
      _db.transaction(() async {
        await _publicEntry(entry);
        final prior = await entryStories(entry);
        for (final id in prior.difference(selected)) {
          await unlink(id, entry);
        }
        for (final id in selected.difference(prior)) {
          await _link(id, entry);
        }
      });

  Future<void> unlink(String story, String entry) => _db.customStatement(
    'DELETE FROM story_entries WHERE story_id=? AND entry_id=?',
    [story, entry],
  );
  Future<void> deleteStory(String story) =>
      _db.customStatement('DELETE FROM stories WHERE id=?', [story]);

  Future<void> storyCover(String id, String? photo) => _db.customStatement(
    '''UPDATE stories SET cover_id=?
 WHERE id=? AND (? IS NULL OR EXISTS(SELECT 1 FROM story_entries l JOIN media_assets m ON l.entry_id=m.entry_id
 JOIN suggested_entries e ON e.id=m.entry_id WHERE l.story_id=stories.id AND m.id=? AND m.kind='photo'
 AND m.removed_at IS NULL AND e.deleted_at IS NULL))''',
    [photo, id, photo, photo],
  );

  Future<void> milestone(
    String story,
    String entry,
    bool enabled,
  ) => _db.customStatement(
    "UPDATE story_entries SET highlight=? WHERE story_id=? AND entry_id=? AND story_id IN (SELECT id FROM stories WHERE kind='chapter')",
    [enabled ? 1 : 0, story, entry],
  );

  Future<void> attributeVoice(
    String story,
    String entry,
    String asset,
    bool enabled,
  ) => _db.transaction(() async {
    await _publicEntry(entry);
    await _db.customStatement(
      enabled
          ? 'INSERT INTO person_audio VALUES(?,?,?) ON CONFLICT DO NOTHING'
          : 'DELETE FROM person_audio WHERE story_id=? AND entry_id=? AND asset_id=?',
      [story, entry, asset],
    );
  });

  Future<void> finishStory(
    Story story,
    DateTime day,
    String closing, {
    String? entry,
    bool first = false,
  }) => _db.transaction(() async {
    if (story.kind == StoryKind.person) throw ArgumentError('人物不能完结');
    if (entry != null) {
      if (story.kind != StoryKind.wish) throw ArgumentError('仅用于愿望');
      await _link(story.id, entry);
      await _db.customStatement(
        'UPDATE story_entries SET highlight=1 WHERE story_id=? AND entry_id=?',
        [story.id, entry],
      );
      if (first) await mark(entry, firstTime: true);
    }
    final n = await _db.customUpdate(
      'UPDATE stories SET paused=0,finished_day=?,closing=?,updated_at=? WHERE id=? AND finished_day IS NULL',
      variables: [
        Variable(_midnight(day)),
        Variable(closing.trim()),
        Variable(DateTime.now().millisecondsSinceEpoch),
        Variable(story.id),
      ],
    );
    if (n != 1) throw StateError('故事状态已变化');
  });

  Future<void> reopenStory(
    String id, {
    bool pause = false,
  }) => _db.transaction(() async {
    await _db.customStatement(
      'UPDATE stories SET finished_day=NULL,paused=?,updated_at=? WHERE id=?',
      [pause ? 1 : 0, DateTime.now().millisecondsSinceEpoch, id],
    );
    await _db.customStatement(
      "UPDATE story_entries SET highlight=0 WHERE story_id=? AND story_id IN (SELECT id FROM stories WHERE kind='wish')",
      [id],
    );
  });
}
