part of 'journal.dart';

// Offsets are recorded at capture time. Comparing MM-DD is intentional:
// leap day has no anniversary until the next leap year.
const _anniversaryWhere =
    '''
  e.deleted_at IS NULL AND $_wall < ?
  AND strftime('%m-%d', $_wall / 1000.0, 'unixepoch') = ?
''';
List<Variable> _anniversaryArgs(DateTime today) => [
  Variable(DateTime.utc(today.year).millisecondsSinceEpoch),
  Variable(
    '${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
  ),
];

typedef MediaTotals = ({int count, int bytes, int duration});
const noMedia = (count: 0, bytes: 0, duration: 0);
MediaTotals _totals(QueryRow row) => (
  count: row.read<int>('n'),
  bytes: row.read<int>('bytes'),
  duration: row.read<int>('duration'),
);

class JournalStats {
  const JournalStats(
    this.daily,
    this.categories,
    this.tags,
    this.media,
    this.firsts,
  );
  final int firsts;
  final Map<DateTime, int> daily;
  final List<({String? name, int count})> categories, tags;
  final Map<String, MediaTotals> media;
  int get count => daily.values.fold(0, (sum, n) => sum + n);
  int get streak {
    int best = 0, run = 0;
    DateTime? last;
    for (final date in daily.keys) {
      run = last != null && date.difference(last).inDays == 1 ? run + 1 : 1;
      if (run > best) best = run;
      last = date;
    }
    return best;
  }

  List<int> get monthly {
    final months = List<int>.filled(12, 0);
    daily.forEach((date, count) => months[date.month - 1] += count);
    return months;
  }
}

extension Insights on EntryRepository {
  Future<int> anniversaryCount(DateTime today) async =>
      (await _db
              .customSelect(
                'SELECT count(*) AS n FROM suggested_entries e WHERE $_anniversaryWhere',
                variables: _anniversaryArgs(today),
              )
              .getSingle())
          .read<int>('n');

  Future<List<Entry>> anniversaries(
    DateTime today, {
    Entry? after,
    int limit = 40,
  }) async {
    final rows = await _db
        .customSelect(
          '''
   SELECT e.*, EXISTS(SELECT 1 FROM text_drafts d WHERE d.entry_id=e.id) AS has_draft
   FROM suggested_entries e WHERE $_anniversaryWhere
   ${after == null ? '' : 'AND (occurred_at,id)<(?,?)'}
   ORDER BY occurred_at DESC,id DESC LIMIT ?
  ''',
          variables: [
            ..._anniversaryArgs(today),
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

  Future<JournalStats> statistics(
    int year, {
    int? month,
  }) => _db.transaction(() async {
    if (year < 1 || year > 9999 || month != null && (month < 1 || month > 12)) {
      throw ArgumentError('日期范围无效');
    }
    final start = DateTime.utc(year, month ?? 1);
    final end = month == null
        ? DateTime.utc(year + 1)
        : DateTime.utc(year, month + 1);
    const period =
        '''e.deleted_at IS NULL AND e.occurred_at>=? AND e.occurred_at<?
    AND $_wall>=? AND $_wall<?''';
    final args = [
      Variable(_midnight(start) - _dayMs),
      Variable(_midnight(end) + _dayMs),
      Variable(_midnight(start)),
      Variable(_midnight(end)),
    ];
    // Count entries independently from many-to-many tags and attachments.
    final days = await _db
        .customSelect(
          '''
   SELECT CAST(($_wall-?)/86400000 AS INTEGER) AS offset_day,count(*) AS n,sum(e.first_time) AS firsts
   FROM public_entries e WHERE $period GROUP BY offset_day ORDER BY offset_day
  ''',
          variables: [Variable(_midnight(start)), ...args],
        )
        .get();
    Future<List<({String? name, int count})>> breakdown(bool tags) async {
      final join = tags
          ? 'JOIN entry_tags et ON et.entry_id=e.id JOIN tags l ON l.id=et.tag_id'
          : 'LEFT JOIN categories l ON l.id=e.category_id';
      final rows = await _db.customSelect('''
    SELECT l.name,count(*) AS n FROM public_entries e $join WHERE $period
    GROUP BY l.id ORDER BY n DESC,l.name COLLATE NOCASE,l.id
   ''', variables: args).get();
      return [
        for (final r in rows)
          (name: r.readNullable<String>('name'), count: r.read<int>('n')),
      ];
    }

    final media = await _db.customSelect('''
    SELECT m.kind,count(*) AS n,sum(m.byte_size) AS bytes,coalesce(sum(m.duration_ms),0) AS duration
    FROM public_entries e JOIN media_assets m ON m.entry_id=e.id
    WHERE $period AND m.removed_at IS NULL GROUP BY m.kind
  ''', variables: args).get();
    return JournalStats(
      {
        for (final row in days)
          start.add(Duration(days: row.read<int>('offset_day'))): row.read<int>(
            'n',
          ),
      },
      await breakdown(false),
      await breakdown(true),
      {for (final r in media) r.read<String>('kind'): _totals(r)},
      days.fold<int>(0, (sum, row) => sum + row.read<int>('firsts')),
    );
  });
}
