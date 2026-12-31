import 'package:flutter/material.dart';
import '../data/journal.dart';
import '../style.dart';
import 'recorder.dart';
import 'moods.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage(this.repo, this.initial, {super.key});
  final EntryRepository repo;
  final DateTime initial;
  @override
  State<StatisticsPage> createState() => _StatisticsState();
}

class _StatisticsState extends State<StatisticsPage> {
  late DateTime focus = DateTime.utc(widget.initial.year, widget.initial.month);
  bool annual = false;
  late Future<JournalStats> future = read();
  Future<JournalStats> read() =>
      widget.repo.statistics(focus.year, month: annual ? null : focus.month);
  void change(DateTime date, bool year) {
    if (date.year < 1 || date.year > 9999) return;
    setState(() {
      focus = DateTime.utc(date.year, date.month);
      annual = year;
      future = read();
    });
  }

  Future<void> pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(focus.year, focus.month),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      initialDatePickerMode: DatePickerMode.year,
      helpText: '选择统计日期',
    );
    if (mounted && d != null) change(d, annual);
  }

  @override
  Widget build(BuildContext context) {
    final today = JournalDay.of(context);
    final colors = Theme.of(context).colorScheme;
    Widget arrow(int direction) {
      final date = DateTime.utc(
        focus.year + (annual ? direction : 0),
        focus.month + (annual ? 0 : direction),
      );
      return IconButton(
        tooltip: direction < 0 ? '上一期' : '下一期',
        onPressed: date.year < 1 || date.year > 9999
            ? null
            : () => change(date, annual),
        icon: Icon(direction < 0 ? Icons.chevron_left : Icons.chevron_right),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('记录统计'),
        actions: [
          TextButton(
            onPressed: () => change(today, annual),
            child: Text(annual ? '今年' : '本月'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('月度')),
                ButtonSegment(value: true, label: Text('年度')),
              ],
              showSelectedIcon: false,
              selected: {annual},
              onSelectionChanged: (s) => change(focus, s.single),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                arrow(-1),
                Flexible(
                  child: TextButton.icon(
                    onPressed: pick,
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_drop_down),
                    label: Text(
                      annual
                          ? '${focus.year} 年'
                          : '${focus.year} 年 ${focus.month} 月',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        color: colors.onSurface,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                arrow(1),
              ],
            ),
            Expanded(
              child: FutureBuilder(
                future: future,
                builder: (ctx, s) {
                  if (s.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (s.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => change(focus, annual),
                        child: const Text('读取失败，重试'),
                      ),
                    );
                  }
                  final data = s.requireData;
                  return ListView(
                    key: ValueKey((focus, annual)),
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 20,
                          ),
                          child: Row(
                            children: [
                              for (final field in [
                                (data.count, '手记'),
                                (data.daily.length, '记录天数'),
                                (data.streak, '最长连续天数'),
                              ])
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        '${field.$1}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                              fontSize: 27,
                                              fontWeight: FontWeight.w700,
                                              color: colors.primary,
                                            ),
                                      ),
                                      Text(
                                        field.$2,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (data.firsts > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Text(
                            '${annual ? "这一年" : "这个月"}，你记录了 ${data.firsts} 个「人生第一次」。',
                            style: TextStyle(color: colors.primary),
                          ),
                        ),
                      Text(
                        annual ? '每月手记' : '每日手记',
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (annual) _months(data) else _calendar(data),
                      const SizedBox(height: 8),
                      Text(
                        data.count == 0
                            ? '这段时间还没有记录'
                            : annual
                            ? '点月份查看月度统计'
                            : '点有记录的日期回到当天',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      if (data.count > 0) ...[
                        if (!annual)
                          MoodMonth(widget.repo, focus, key: ValueKey(focus)),
                        const Divider(height: 32),
                        Text('素材', style: Theme.of(ctx).textTheme.titleMedium),
                        for (final kind in [
                          ('photo', '照片', Icons.image_outlined),
                          ('video', '视频', Icons.movie_outlined),
                          ('audio', '录音', Icons.mic_none_rounded),
                        ])
                          _media(
                            kind.$3,
                            kind.$2,
                            data.media[kind.$1] ?? noMedia,
                          ),
                        _breakdown('分类', data.categories, data.count),
                        _breakdown('常用标签', data.tags, data.count),
                        const SizedBox(height: 20),
                        Text(
                          '按记录发生时的当地日期统计。每条记录只计一次，多标签分别计数。草稿、回收站与已移除附件不计入。',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _media(IconData icon, String name, MediaTotals m) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(icon),
    title: Text(name),
    trailing: Text(
      '${m.count} ${name == "照片" ? "张" : "段"}${name != "照片" && m.duration > 0 ? "  ·  ${durationText(Duration(milliseconds: m.duration))}" : ""}',
    ),
  );
  Widget _breakdown(
    String title,
    List<({String? name, int count})> rows,
    int total,
  ) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        for (final row in rows.take(8))
          Padding(
            padding: const EdgeInsets.only(top: 11),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.name ?? '未分类',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: LinearProgressIndicator(
                    value: row.count / total,
                    borderRadius: BorderRadius.circular(5),
                    minHeight: 7,
                  ),
                ),
                SizedBox(
                  width: 54,
                  child: Text('${row.count}', textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
        if (rows.length > 8) const Text('显示前 8 项'),
      ],
    );
  }

  Widget _months(JournalStats stats) {
    final c = Theme.of(context).colorScheme;
    final counts = stats.monthly;
    final peak = counts.fold(1, (a, b) => a > b ? a : b);
    return GridView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 12,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 68,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      itemBuilder: (_, i) => Material(
        borderRadius: BorderRadius.circular(13),
        color: c.surfaceContainerLow,
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: () => change(DateTime.utc(focus.year, i + 1), false),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${i + 1}月 · ${counts[i]} 条',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(height: 9),
                LinearProgressIndicator(
                  value: counts[i] / peak,
                  backgroundColor: c.outlineVariant,
                  borderRadius: BorderRadius.circular(5),
                  minHeight: 6,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _calendar(JournalStats data) {
    final c = Theme.of(context).colorScheme;
    final peak = data.daily.values.fold(1, (a, b) => a > b ? a : b);
    return Column(
      children: [
        Row(
          children: [
            for (final w in '一二三四五六日'.split(''))
              Expanded(
                child: Center(
                  child: Text(w, style: Theme.of(context).textTheme.bodySmall),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 47,
            mainAxisSpacing: 3,
            crossAxisSpacing: 3,
          ),
          itemCount:
              focus.weekday -
              1 +
              DateUtils.getDaysInMonth(focus.year, focus.month),
          itemBuilder: (_, i) {
            final day = i - focus.weekday + 2;
            if (day < 1) return const SizedBox.shrink();
            final date = DateTime.utc(focus.year, focus.month, day);
            final count = data.daily[date] ?? 0;
            final intense = count / peak > .65;
            final ink = intense
                ? c.onPrimary
                : count > 0
                ? c.onPrimaryContainer
                : c.onSurfaceVariant;
            return Semantics(
              label: '$day 日，$count 条手记',
              child: Material(
                color: count == 0
                    ? Colors.transparent
                    : intense
                    ? c.primary
                    : c.primaryContainer,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  onTap: count == 0
                      ? null
                      : () => Navigator.pop(
                          context,
                          DateTime(date.year, date.month, date.day),
                        ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$day',
                            style: TextStyle(fontSize: 13, color: ink),
                          ),
                          if (count > 0)
                            Text(
                              '$count 条',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: ink,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
