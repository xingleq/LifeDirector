part of 'journal.dart';

enum Collection {
  favorites('珍藏回忆'),
  firsts('人生第一次'),
  private('私密记录');

  const Collection(this.title);
  final String title;
}

enum Mood {
  happy('开心'),
  calm('平静'),
  loved('幸福'),
  hopeful('期待'),
  sad('低落'),
  tired('疲惫'),
  angry('生气'),
  anxious('焦虑'),
  moved('感动'),
  lonely('孤独'),
  surprised('惊喜'),
  relieved('释然');

  const Mood(this.title);
  final String title;
}

class Traits {
  const Traits([this.moods = const [], this.states = const []]);
  final List<Mood> moods;
  final List<String> states;
  String get description =>
      [...moods.map((m) => m.title), ...states].join(' · ');
}

typedef Sound = ({
  String entryId,
  Note note,
  MediaItem media,
  MediaItem? cover,
});

extension Moments on EntryRepository {
  Future<void> _replaceTraits(String id, Traits traits) async {
    if (traits.moods.length > 2) throw ArgumentError('最多选择两种心情');
    await _db.customStatement('DELETE FROM entry_traits WHERE entry_id=?', [
      id,
    ]);
    for (final group in {
      'mood': traits.moods.map((m) => m.name),
      'state': traits.states,
    }.entries) {
      for (final pair in group.value.indexed) {
        await _db.customStatement(
          'INSERT INTO entry_traits(entry_id,kind,value,position) VALUES(?,?,?,?)',
          [id, group.key, pair.$2.trim(), pair.$1],
        );
      }
    }
  }

  Future<void> mark(
    String id, {
    bool? favorite,
    bool? firstTime,
    bool? private,
    Traits? traits,
  }) => _db.transaction(() async {
    final count = await _db.customUpdate(
      '''
      UPDATE entries SET favorite=coalesce(?,favorite), first_time=coalesce(?,first_time),
      is_private=coalesce(?,is_private),updated_at=? WHERE id=? AND deleted_at IS NULL
    ''',
      variables: [
        for (final v in [favorite, firstTime, private])
          Variable<int>(
            v == null
                ? null
                : v
                ? 1
                : 0,
          ),
        Variable(DateTime.now().millisecondsSinceEpoch),
        Variable(id),
      ],
    );
    if (count != 1) throw StateError('手记已移除');
    if (traits != null) await _replaceTraits(id, traits);
  });

  Future<Map<int, List<Mood>>> moodDays(DateTime month) async {
    final start = _midnight(DateTime.utc(month.year, month.month));
    final end = _midnight(DateTime.utc(month.year, month.month + 1));
    final rows = await _db
        .customSelect(
          '''
      SELECT CAST(($_wall-?)/86400000 AS INTEGER)+1 AS day, t.value
      FROM public_entries e JOIN entry_traits t ON t.entry_id=e.id
      WHERE e.deleted_at IS NULL AND t.kind='mood' AND $_wall>=? AND $_wall<?
      ORDER BY e.occurred_at DESC,e.id,t.position
    ''',
          variables: [Variable(start), Variable(start), Variable(end)],
        )
        .get();
    final result = <int, List<Mood>>{};
    for (final row in rows) {
      final m = Mood.values.asNameMap()[row.read<String>('value')];
      if (m != null) (result[row.read<int>('day')] ??= []).add(m);
    }
    return result;
  }

  Future<List<Sound>> sounds() async {
    final rows = await _db.customSelect('''
      SELECT m.*, e.title,e.body,e.occurred_at,e.offset_minutes,
        (SELECT a.relative_path FROM media_assets a WHERE a.entry_id=e.id AND a.removed_at IS NULL AND a.kind='photo' ORDER BY a.position LIMIT 1) AS cover_path
      FROM media_assets m JOIN public_entries e ON m.entry_id=e.id
      WHERE e.deleted_at IS NULL AND m.kind='audio' AND m.removed_at IS NULL
      ORDER BY m.added_at DESC, m.id
    ''').get();
    return [
      for (final r in rows)
        (
          entryId: r.read<String>('entry_id'),
          note: Note.fromRow(r),
          media: MediaItem.fromRow(r, _file(r.read('relative_path'))),
          cover: r.readNullable<String>('cover_path') == null
              ? null
              : MediaItem(
                  'cover-${r.read<String>('id')}',
                  _file(r.read('cover_path')),
                  false,
                  null,
                ),
        ),
    ];
  }

  Future<void> renameSound(
    String id, {
    required String title,
    required String category,
    required bool favorite,
  }) async {
    final n = await _db.customUpdate(
      '''
     UPDATE media_assets SET audio_title=?,audio_category=?,audio_favorite=?
     WHERE id=? AND kind='audio' AND removed_at IS NULL
     AND entry_id IN (SELECT id FROM public_entries WHERE deleted_at IS NULL)
    ''',
      variables: [
        Variable(title.trim()),
        Variable(category.trim()),
        Variable(favorite ? 1 : 0),
        Variable(id),
      ],
    );
    if (n != 1) throw StateError('录音不可用');
  }
}
