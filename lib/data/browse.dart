part of 'journal.dart';

// Compare wall dates as UTC components to keep the original local day,
// independent of the viewing device's time zone and daylight saving.
const _wall = '(e.occurred_at + 60000 * e.offset_minutes)';
const _dayMs = 86400000;
int _midnight(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch;

typedef DayPreview = ({int count, MediaItem? cover});
typedef FilmWindow = ({int total, int index, int start, List<Entry> frames});

extension Browsing on EntryRepository {
  File get _preference =>
      File(p.join(_libraries.parent.path, 'inspiration.json'));
  Future<bool> inspirationHidden(DateTime day) async {
    if (!hasStorage) return false;
    try {
      final file = _preference;
      if (!await file.exists()) return false;
      final data = jsonDecode(await file.readAsString());
      return data is Map && data['hiddenDay'] == _midnight(day);
    } on FormatException {
      return false;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> hideInspiration(DateTime? day) async {
    if (hasStorage) {
      await _writeOnce(_preference, {
        'hiddenDay': day == null ? null : _midnight(day),
      });
    }
  }

  Future<Map<int, DayPreview>> monthDays(DateTime month) async {
    // Include neighboring dates shown in the Monday–Sunday week strip.
    final start = DateTime.utc(month.year, month.month, -5);
    final end = DateTime.utc(month.year, month.month + 1, 7);
    final rows = await _db
        .customSelect(
          '''
    WITH days AS (
     SELECT e.id, e.occurred_at, CAST(($_wall - ?) / 86400000 AS INTEGER)+1 AS day
     FROM public_entries e WHERE deleted_at IS NULL
     AND e.occurred_at>=? AND e.occurred_at<? AND $_wall>=? AND $_wall<?
    ), ranked AS (
     SELECT d.day,m.*,row_number() OVER(PARTITION BY d.day
        ORDER BY d.occurred_at DESC,d.id DESC,m.position) AS rank
     FROM days d JOIN media_assets m ON m.entry_id=d.id
     WHERE d.id IN (SELECT id FROM suggested_entries) AND m.removed_at IS NULL AND m.kind IN ('photo','video')
    )
    SELECT counts.day AS number,counts.n,r.* FROM
     (SELECT day,count(*) AS n FROM days GROUP BY day) AS counts
     LEFT JOIN ranked r ON r.day=counts.day AND r.rank=1
   ''',
          variables: [
            Variable(_midnight(start)),
            Variable(_midnight(start) - _dayMs),
            Variable(_midnight(end) + _dayMs),
            Variable(_midnight(start)),
            Variable(_midnight(end)),
          ],
        )
        .get();
    return {
      for (final r in rows)
        _midnight(start) + (r.read<int>('number') - 1) * _dayMs: (
          count: r.read<int>('n'),
          cover: r.readNullable<String>('id') == null
              ? null
              : MediaItem.fromRow(r, _file(r.read('relative_path'))),
        ),
    };
  }

  Future<List<MediaItem>> monthPhotos(DateTime month) async {
    final start = DateTime.utc(month.year, month.month);
    final end = DateTime.utc(month.year, month.month + 1);
    final rows = await _db
        .customSelect(
          '''
    SELECT m.* FROM public_entries e JOIN media_assets m ON m.entry_id=e.id
    WHERE e.deleted_at IS NULL AND m.kind='photo' AND m.removed_at IS NULL
    AND $_wall>=? AND $_wall<? ORDER BY e.occurred_at DESC,e.id DESC,m.position
   ''',
          variables: [Variable(_midnight(start)), Variable(_midnight(end))],
        )
        .get();
    return [
      for (final r in rows)
        MediaItem.fromRow(r, _file(r.read('relative_path'))),
    ];
  }

  Future<FilmWindow> memories(int requested) => _db.transaction(() async {
    final total =
        (await _db
                .customSelect(
                  'SELECT count(*) AS n FROM suggested_entries WHERE deleted_at IS NULL',
                )
                .getSingle())
            .read<int>('n');
    final index = total == 0 ? 0 : requested.clamp(0, total - 1);
    final start = (index - 2).clamp(0, total < 5 ? 0 : total - 5);
    final rows = await _db
        .customSelect(
          '''
     SELECT e.*,EXISTS(SELECT 1 FROM text_drafts d WHERE d.entry_id=e.id) AS has_draft
     FROM suggested_entries e WHERE deleted_at IS NULL
     ORDER BY occurred_at DESC,id DESC LIMIT 5 OFFSET ?
   ''',
          variables: [Variable(start)],
        )
        .get();
    return (
      total: total,
      index: index,
      start: start,
      frames: await _withMedia(rows),
    );
  });
}
