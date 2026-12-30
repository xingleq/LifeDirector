import 'package:flutter/material.dart';
import '../data/journal.dart';

class MoodIcon extends StatelessWidget {
  const MoodIcon(this.mood, {super.key, this.size = 34});
  final Mood mood;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: mood.title,
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: ClipRect(
        child: OverflowBox(
          minWidth: 4 * size,
          maxWidth: 4 * size,
          minHeight: 3 * size,
          maxHeight: 3 * size,
          alignment: Alignment(
            -1 + 2 * (mood.index % 4) / 3,
            (mood.index ~/ 4) - 1.0,
          ),
          child: Image.asset(
            'assets/brand/moods.png',
            fit: BoxFit.fill,
            excludeFromSemantics: true,
          ),
        ),
      ),
    ),
  );
}

Future<Traits?> pickTraits(BuildContext context, Traits original) async {
  final moods = original.moods.toSet(), states = original.states.toSet();
  final all = {'充实', '忙碌', '放松', '疲惫', ...states};
  final custom = GlobalKey<FormFieldState<String>>();
  return await showModalBottomSheet<Traits>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) => StatefulBuilder(
      builder: (context, refresh) {
        final theme = Theme.of(context);
        void add(String value) {
          final s = value.trim();
          if (s.isEmpty) return;
          refresh(() {
            all.add(s);
            states.add(s);
          });
          custom.currentState?.reset();
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              18,
              0,
              18,
              MediaQuery.viewInsetsOf(context).bottom + 16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('此刻的心情', style: theme.textTheme.titleLarge),
                    ),
                    Text('最多两种 · ${moods.length}/2'),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, b) => Wrap(
                    runSpacing: 6,
                    spacing: 6,
                    children: [
                      for (final mood in Mood.values)
                        SizedBox(
                          width: (b.maxWidth - 18) / 4,
                          child: Semantics(
                            selected: moods.contains(mood),
                            child: Material(
                              borderRadius: BorderRadius.circular(16),
                              color: moods.contains(mood)
                                  ? theme.colorScheme.primaryContainer
                                  : theme.colorScheme.surfaceContainerLow,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => refresh(() {
                                  if (!moods.remove(mood)) {
                                    if (moods.length >= 2) {
                                      moods.remove(moods.first);
                                    }
                                    moods.add(mood);
                                  }
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Column(
                                    children: [
                                      MoodIcon(mood, size: 44),
                                      Text(
                                        '${moods.contains(mood) ? "✓ " : ""}${mood.title}',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('生活状态', style: theme.textTheme.titleMedium),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final s in all)
                      FilterChip(
                        label: Text(s),
                        selected: states.contains(s),
                        onSelected: (on) => refresh(() {
                          if (on) {
                            states.add(s);
                          } else {
                            states.remove(s);
                          }
                        }),
                      ),
                  ],
                ),
                TextFormField(
                  key: custom,
                  maxLength: 24,
                  onFieldSubmitted: add,
                  decoration: InputDecoration(
                    hintText: '自定义状态',
                    suffixIcon: IconButton(
                      tooltip: '添加状态',
                      icon: const Icon(Icons.add),
                      onPressed: () => add(custom.currentState?.value ?? ''),
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      add(custom.currentState?.value ?? '');
                      Navigator.pop(
                        sheet,
                        Traits(moods.toList(), states.toList()),
                      );
                    },
                    child: const Text('确认选择'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class MoodMonth extends StatefulWidget {
  const MoodMonth(this.repo, this.focus, {super.key});
  final EntryRepository repo;
  final DateTime focus;
  @override
  State<MoodMonth> createState() => _MoodMonthState();
}

class _MoodMonthState extends State<MoodMonth> {
  late final future = widget.repo.moodDays(widget.focus);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: future,
    builder: (context, snap) {
      final days = snap.data;
      if (days == null || days.isEmpty) return const SizedBox.shrink();
      final month = widget.focus;
      final count = DateUtils.getDaysInMonth(month.year, month.month);
      final first = DateTime.utc(month.year, month.month).weekday;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 32),
          Text('心情日历', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, b) {
              final width = b.maxWidth / 7;
              return Wrap(
                children: [
                  for (final c in '一二三四五六日'.split(''))
                    SizedBox(
                      width: width,
                      child: Center(child: Text(c)),
                    ),
                  for (int i = 1; i < first; i++) SizedBox(width: width),
                  for (int i = 1; i <= count; i++)
                    SizedBox(
                      width: width,
                      child: InkWell(
                        onTap: days.containsKey(i)
                            ? () => Navigator.pop(
                                context,
                                DateTime(month.year, month.month, i),
                              )
                            : null,
                        child: Column(
                          children: [
                            if (days[i] != null)
                              MoodIcon(
                                days[i]!.first,
                                size: width.clamp(20, 36).toDouble(),
                              )
                            else
                              SizedBox(height: width.clamp(20, 36).toDouble()),
                            Text(
                              '$i',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final m in Mood.values)
                if (days.values.any((v) => v.contains(m)))
                  Text(
                    '${m.title} ${days.values.expand((v) => v).where((v) => v == m).length} 次',
                  ),
            ],
          ),
          const Text('每天显示最近记录的首个心情，点日期回看。', style: TextStyle(fontSize: 12)),
        ],
      );
    },
  );
}
