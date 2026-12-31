import 'package:flutter/material.dart';
import '../data/journal.dart';
import '../style.dart';
import 'editor.dart';
import 'media_widgets.dart';

class JournalCalendar extends StatelessWidget {
  const JournalCalendar({
    super.key,
    required this.focus,
    required this.month,
    required this.selected,
    required this.days,
    required this.onDay,
    required this.onMonth,
    required this.toggle,
    required this.photos,
  });
  final DateTime focus;
  final bool month, selected;
  final Map<int, DayPreview> days;
  final ValueChanged<DateTime> onDay, onMonth;
  final VoidCallback toggle, photos;
  static const weekdays = '一二三四五六日';
  DateTime _day(int offset) =>
      DateTime(focus.year, focus.month, focus.day + offset);
  @override
  Widget build(BuildContext context) {
    final today = JournalDay.of(context);
    final colors = Theme.of(context).colorScheme;
    final first = DateTime(focus.year, focus.month);
    final length = DateUtils.getDaysInMonth(focus.year, focus.month);
    final title = month
        ? '${focus.year} 年 ${focus.month} 月'
        : selected
        ? '这一天'
        : '生活时间线';
    Widget nav(int delta) => IconButton(
      tooltip: delta < 0 ? '上个月' : '下个月',
      onPressed:
          focus.year == 1 && focus.month == 1 && delta < 0 ||
              focus.year == 9999 && focus.month == 12 && delta > 0
          ? null
          : () => onMonth(DateTime(focus.year, focus.month + delta)),
      icon: Icon(delta < 0 ? Icons.chevron_left : Icons.chevron_right),
    );
    Widget tile(DateTime d) {
      final preview =
          days[DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch];
      final cover = month ? preview?.cover : null;
      final active = DateUtils.isSameDay(focus, d);
      final current = DateUtils.isSameDay(today, d);
      final ink = cover != null
          ? Colors.white
          : active
          ? colors.onPrimary
          : current
          ? colors.primary
          : colors.onSurface;
      final edge = BorderRadius.circular(month ? 11 : 24);
      return Semantics(
        button: true,
        selected: active,
        label: dateText(d),
        excludeSemantics: true,
        onTap: () => onDay(d),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: month ? 2 : 5, vertical: 2),
          child: Material(
            color: active
                ? colors.primary
                : preview == null || !month
                ? Colors.transparent
                : colors.primaryContainer,
            borderRadius: edge,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onDay(d),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (cover != null) ...[
                    Cover(cover, width: 150),
                    const ColoredBox(color: Colors.black38),
                  ],
                  if (active && cover != null)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: edge,
                        border: Border.all(color: colors.primary, width: 3),
                      ),
                    ),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!month)
                        Text(
                          weekdays[d.weekday - 1],
                          style: TextStyle(
                            fontSize: 11,
                            color: active ? ink : colors.onSurfaceVariant,
                          ),
                        ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${d.day}',
                          maxLines: 1,
                          style: TextStyle(
                            color: ink,
                            fontWeight: active || current || preview != null
                                ? FontWeight.bold
                                : FontWeight.w400,
                            fontSize: month ? 13 : 15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (cover == null)
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: preview == null
                                ? Colors.transparent
                                : active
                                ? ink
                                : colors.primary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final height = MediaQuery.textScalerOf(context).scale(15);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 5),
      child: Column(
        children: [
          Row(
            children: [
              if (month) nav(-1),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: InkWell(
                      onTap: !month
                          ? null
                          : () async {
                              final result = await showDatePicker(
                                context: context,
                                initialDate: focus,
                                initialDatePickerMode: DatePickerMode.year,
                                helpText: '跳转到指定日期',
                                firstDate: DateTime(1),
                                lastDate: DateTime(9999, 12, 31),
                              );
                              if (context.mounted && result != null) {
                                onDay(result);
                              }
                            },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontSize: month ? 21 : 25),
                          ),
                          if (month) const Icon(Icons.arrow_drop_down),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (month) nav(1),
              TextButton.icon(
                onPressed: month ? photos : toggle,
                style: TextButton.styleFrom(
                  foregroundColor: month
                      ? colors.primary
                      : colors.onSurfaceVariant,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                ),
                icon: Icon(
                  month
                      ? Icons.grid_view_rounded
                      : Icons.calendar_today_outlined,
                  size: 16,
                ),
                label: Text(
                  month ? '照片墙' : '${focus.month} 月 ${focus.day} 日',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          if (month) ...[
            Row(
              children: [
                for (final w in weekdays.split(''))
                  Expanded(
                    child: Center(
                      child: Text(
                        w,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            GridView.builder(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: height + 31,
              ),
              itemCount: first.weekday - 1 + length,
              itemBuilder: (_, i) => i < first.weekday - 1
                  ? const SizedBox.shrink()
                  : tile(
                      DateTime(focus.year, focus.month, i - first.weekday + 2),
                    ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: toggle,
                  icon: const Icon(Icons.view_week_outlined, size: 16),
                  label: const Text('收起月历'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => onDay(today),
                  child: const Text('回到今天'),
                ),
              ],
            ),
            const Divider(height: 1),
          ] else
            SizedBox(
              height: height * 2 + 30,
              child: Row(
                children: [
                  for (var i = 1; i <= 7; i++)
                    Expanded(child: tile(_day(i - focus.weekday))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class PhotoWall extends StatefulWidget {
  const PhotoWall(this.repository, this.month, {super.key});
  final EntryRepository repository;
  final DateTime month;
  @override
  State<PhotoWall> createState() => _PhotoWallState();
}

class _PhotoWallState extends State<PhotoWall> {
  late Future<List<MediaItem>> photos = widget.repository.monthPhotos(
    widget.month,
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${widget.month.year} 年 ${widget.month.month} 月 · 照片墙'),
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: photos,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(
                  () => photos = widget.repository.monthPhotos(widget.month),
                ),
                child: const Text('读取失败，重试'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.requireData;
          if (items.isEmpty) return const Center(child: Text('这个月还没有照片'));
          return GridView.builder(
            padding: const EdgeInsets.all(9),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) => Semantics(
              label: '照片 ${i + 1}',
              button: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: GestureDetector(
                  onTap: () => showPhotos(context, items, i),
                  child: Cover(items[i], width: 360),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
