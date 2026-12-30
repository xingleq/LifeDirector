import 'dart:async';
import 'package:flutter/material.dart';
import '../data/journal.dart';
import '../opening.dart';
import '../style.dart';
import 'backup_page.dart';
import 'capture.dart';
import 'editor.dart';
import 'media_widgets.dart';
import 'organize_page.dart';
import 'recorder.dart';
import 'timeline_widgets.dart';

part 'story_detail.dart';
part 'letters.dart';

Future<T?> _push<T>(BuildContext context, Widget page) =>
    Navigator.push<T>(context, MaterialPageRoute(builder: (_) => page));
void _error(BuildContext context, [String message = '操作未完成，请检查本机存储后重试']) {
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<void> _writeNote(
  BuildContext context,
  EntryRepository repo,
  Future<void> Function(String) link,
) async {
  final draft = await repo.draft(null);
  if (!context.mounted) return;
  if (draft != null &&
      !await confirmAction(context, '有一份未保存的手记，继续填写并关联？', '继续草稿')) {
    return;
  }
  if (context.mounted) {
    await _push<bool>(context, NoteEditor(repo, draft: draft, associate: link));
  }
}

String _summary(Entry e) => e.note.title.isNotEmpty
    ? e.note.title
    : e.note.body.isNotEmpty
    ? e.note.body
    : '${e.media.length} 份素材';
Widget _thumb(MediaItem m) => ClipRRect(
  borderRadius: BorderRadius.circular(10),
  child: SizedBox.square(dimension: 50, child: Cover(m, width: 180)),
);
Future<void> _read(BuildContext context, Entry entry) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: MediaContent(
            entry.media,
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateText(entry.note.wallTime),
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                if (entry.note.title.isNotEmpty)
                  Text(
                    entry.note.title,
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                if (entry.note.body.isNotEmpty)
                  SelectableText(
                    entry.note.body,
                    style: const TextStyle(height: 1.7, fontSize: 17),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

Future<DateTime?> _date(
  BuildContext context,
  DateTime? day, {
  DateTime? min,
  DateTime? max,
}) {
  final first = min ?? DateTime(1), last = max ?? DateTime(9999, 12, 31);
  final d = day ?? DateTime.now();
  final local = DateTime(d.year, d.month, d.day);
  return showDatePicker(
    context: context,
    initialDate: local.isBefore(first)
        ? first
        : local.isAfter(last)
        ? last
        : local,
    firstDate: first,
    lastDate: last,
  );
}

Widget _dayPicker(
  BuildContext context,
  String title,
  DateTime? day,
  ValueChanged<DateTime?> change, {
  bool clear = true,
}) => ListTile(
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.calendar_today_outlined, size: 19),
  title: Text(title),
  subtitle: Text(day == null ? '选填' : dateText(day)),
  trailing: day != null && clear
      ? IconButton(icon: const Icon(Icons.close), onPressed: () => change(null))
      : null,
  onTap: () async {
    final d = await _date(context, day);
    if (d != null && context.mounted) change(d);
  },
);

class StoriesHome extends StatelessWidget {
  const StoriesHome(this.repo, this.refresh, {super.key});
  final EntryRepository repo;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), c = theme.colorScheme;
    Future<void> visit(Widget page) async {
      await _push<void>(context, page);
      if (context.mounted) refresh();
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        InkWell(
          onTap: () => visit(LettersPage(repo)),
          borderRadius: BorderRadius.circular(24),
          child: const _Tide('时光胶囊', '寄一封信，给以后的自己'),
        ),
        const SizedBox(height: 22),
        for (final (kind, icon, hint) in [
          (StoryKind.chapter, Icons.auto_stories_outlined, '把散落的日子，写成一章'),
          (StoryKind.person, Icons.people_alt_outlined, '留住共同的经历和熟悉的声音'),
          (StoryKind.wish, Icons.star_border_rounded, '那些有一天想做的事'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: c.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                leading: CircleAvatar(
                  backgroundColor: c.primaryContainer,
                  foregroundColor: c.primary,
                  child: Icon(icon),
                ),
                title: Text(kind.label, style: theme.textTheme.titleMedium),
                subtitle: Text(hint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => visit(_Shelf(repo, kind)),
              ),
            ),
          ),
        FutureBuilder(
          future: repo.recentStories(),
          builder: (ctx, snap) {
            final rows = snap.data;
            if (snap.connectionState != ConnectionState.done ||
                rows == null ||
                rows.isEmpty) {
              return const SizedBox.shrink();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                Text('最近翻阅', style: theme.textTheme.titleSmall),
                for (final item in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(item.kind.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => visit(_Detail(repo, item.id)),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<String?> _editStory(
  BuildContext context,
  EntryRepository repo,
  StoryKind kind, [
  Story? story,
]) async {
  final person = kind == StoryKind.person, chapter = kind == StoryKind.chapter;
  String title = story?.title ?? '', intro = story?.intro ?? '';
  DateTime? start =
          story?.start ?? (kind == StoryKind.wish ? DateTime.now() : null),
      end = story?.end;
  bool manual = story?.manual ?? false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        scrollable: true,
        title: Text(
          '${story == null ? "新建" : "编辑"}${chapter
              ? "章节"
              : person
              ? "人物"
              : "愿望"}',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: title,
              autofocus: story == null,
              maxLength: 100,
              decoration: InputDecoration(labelText: kind.field),
              onChanged: (v) => update(() => title = v),
            ),
            TextFormField(
              initialValue: intro,
              minLines: 1,
              maxLines: person ? 1 : 4,
              decoration: InputDecoration(
                labelText: person
                    ? '关系（选填）'
                    : chapter
                    ? '前言（选填）'
                    : '为什么想做（选填）',
              ),
              onChanged: (v) => intro = v,
            ),
            _dayPicker(
              ctx,
              person
                  ? '初识日'
                  : chapter
                  ? '开始日'
                  : '许愿日',
              start,
              (v) => update(() => start = v),
              clear: kind != StoryKind.wish,
            ),
            if (!person)
              _dayPicker(
                ctx,
                chapter ? '结束日' : '希望在这天实现',
                end,
                (v) => update(() => end = v),
              ),
            if (chapter &&
                start != null &&
                end != null &&
                DateUtils.dateOnly(end!).isBefore(DateUtils.dateOnly(start!)))
              const Text('结束日不能早于开始日'),
            if (person)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('仅手动查看'),
                subtitle: const Text('相关手记不再出现在放映厅、那年今日和自动封面'),
                value: manual,
                onChanged: (v) => update(() => manual = v),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed:
                title.trim().isEmpty ||
                    (chapter &&
                        start != null &&
                        end != null &&
                        DateUtils.dateOnly(
                          end!,
                        ).isBefore(DateUtils.dateOnly(start!)))
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return null;
  try {
    return await repo.saveStory(
      kind,
      title,
      id: story?.id,
      intro: intro,
      start: start,
      end: end,
      manual: manual,
    );
  } catch (_) {
    if (context.mounted) _error(context);
    return null;
  }
}

class _Shelf extends StatefulWidget {
  const _Shelf(this.repo, this.kind);
  final EntryRepository repo;
  final StoryKind kind;
  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  late Future<List<Story>> items = widget.repo.stories(widget.kind);
  String query = '';
  String? status;
  void reload() => setState(() {
    items = widget.repo.stories(widget.kind);
  });
  Future<void> visit(String? id) async {
    if (id == null || !mounted) return;
    await _push<void>(context, _Detail(widget.repo, id));
    if (mounted) reload();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind, theme = Theme.of(context), c = theme.colorScheme;
    final person = kind == StoryKind.person;
    return Scaffold(
      appBar: AppBar(title: Text(kind.label)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async =>
            visit(await _editStory(context, widget.repo, kind)),
        icon: const Icon(Icons.add),
        label: Text(
          person
              ? '新建人物'
              : kind == StoryKind.chapter
              ? '新建章节'
              : '许个愿',
        ),
      ),
      body: FutureBuilder(
        future: items,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(onPressed: reload, child: const Text('重新读取')),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snap.requireData;
          final rows = data
              .where(
                (s) =>
                    (status == null || s.status == status) &&
                    ('${s.title} ${s.intro}').toLowerCase().contains(
                      query.toLowerCase(),
                    ),
              )
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
            children: [
              if (data.isNotEmpty)
                TextField(
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: c.surfaceContainerLow,
                    prefixIcon: const Icon(Icons.search),
                    hintText: '搜索${kind.field}',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => setState(() => query = v.trim()),
                ),
              if (!person && data.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final name
                        in kind == StoryKind.wish
                            ? ['想做', '已实现', '暂时搁置']
                            : ['进行中', '已完结'])
                      FilterChip(
                        selected: status == name,
                        onSelected: (on) =>
                            setState(() => status = on ? name : null),
                        label: Text(name),
                      ),
                  ],
                ),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 84, 18, 40),
                  child: Column(
                    children: [
                      Icon(
                        person
                            ? Icons.people_outline
                            : kind == StoryKind.wish
                            ? Icons.star_border
                            : Icons.auto_stories_outlined,
                        size: 46,
                        color: c.primary,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        data.isNotEmpty
                            ? '没有匹配的故事'
                            : person
                            ? '先写一个熟悉的称呼。\n以后，可以在这里听见熟悉的声音。'
                            : kind == StoryKind.wish
                            ? '想去的地方，想见的人，想学的事。\n没有期限也没关系。'
                            : '给一段日子取个名字。\n旧手记也可以成为故事的开头。',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(height: 1.8),
                      ),
                    ],
                  ),
                ),
              for (final s in rows)
                Card(
                  color: c.surfaceContainerLow,
                  elevation: 0,
                  margin: const EdgeInsets.only(top: 12),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(14),
                    leading: person
                        ? CircleAvatar(child: Text(s.title.characters.first))
                        : Icon(
                            kind == StoryKind.chapter
                                ? Icons.book_outlined
                                : s.finished != null
                                ? Icons.check_circle
                                : Icons.star_border,
                            color: c.primary,
                          ),
                    title: Text(s.title),
                    subtitle: Text('${s.status}  ·  ${s.count} 条手记'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => visit(s.id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class LinkStories extends StatefulWidget {
  const LinkStories(this.repo, this.entry, {super.key});
  final EntryRepository repo;
  final Entry entry;
  @override
  State<LinkStories> createState() => _LinkState();
}

class _LinkState extends State<LinkStories> {
  List<Story>? stories;
  Set<String> selected = {};
  String query = '';
  bool saving = false, failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([String? added]) async {
    try {
      final data = await widget.repo.stories();
      if (added == null) {
        selected = await widget.repo.entryStories(widget.entry.id);
      } else {
        selected.add(added);
      }
      if (mounted) {
        setState(() {
          stories = data;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      await widget.repo.setEntryStories(widget.entry.id, selected);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        _error(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('关联故事'),
      actions: [
        TextButton(
          onPressed: saving || stories == null ? null : save,
          child: const Text('保存关联'),
        ),
      ],
    ),
    body: failed
        ? Center(
            child: TextButton(onPressed: load, child: const Text('重新读取')),
          )
        : stories == null
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索章节、人物和愿望',
                ),
                onChanged: (v) => setState(() => query = v.trim()),
              ),
              for (final k in StoryKind.values) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    k.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  trailing: TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('新建'),
                    onPressed: () async {
                      final id = await _editStory(context, widget.repo, k);
                      if (id != null && mounted) await load(id);
                    },
                  ),
                ),
                for (final s in stories!.where(
                  (s) => s.kind == k && s.title.contains(query),
                ))
                  CheckboxListTile(
                    title: Text(s.title),
                    subtitle: Text(s.status),
                    value: selected.contains(s.id),
                    onChanged: (on) => setState(() {
                      if (on == true) {
                        selected.add(s.id);
                      } else {
                        selected.remove(s.id);
                      }
                    }),
                  ),
                const Divider(),
              ],
            ],
          ),
  );
}

class _Picker extends StatefulWidget {
  const _Picker(this.repo, {this.single = false, this.story});
  final EntryRepository repo;
  final bool single;
  final Story? story;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final picked = <String, Entry>{};
  String query = '';
  LabelFilter filter = const LabelFilter();
  int limit = 40;
  late DateTime? from = widget.story?.kind == StoryKind.chapter
      ? widget.story?.start
      : null;
  late DateTime? through = widget.story?.kind == StoryKind.chapter
      ? widget.story?.end
      : null;
  late Future<List<Entry>> rows = fetch();
  Future<List<Entry>> fetch() => widget.repo.list(
    from: from,
    through: through,
    filter: filter,
    query: query,
    limit: limit + 1,
  );
  void reload() => setState(() {
    rows = fetch();
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('选择手记'),
      actions: [
        IconButton(
          tooltip: '分类与标签',
          icon: const Icon(Icons.tune),
          onPressed: () async {
            final v = await _push<LabelFilter>(
              context,
              OrganizePage(widget.repo, filter),
            );
            if (mounted && v != null) {
              filter = v;
              reload();
            }
          },
        ),
        if (!widget.single)
          TextButton(
            onPressed: picked.isEmpty
                ? null
                : () => Navigator.pop(context, picked.values.toList()),
            child: Text('添加 (${picked.length})'),
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          decoration: const InputDecoration(
            hintText: '搜索文字、分类或标签',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) {
            query = v;
            limit = 40;
            reload();
          },
        ),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              label: Text(from == null ? '起始日期' : dateText(from!)),
              onPressed: () async {
                final v = await _date(context, from);
                if (v != null && mounted) {
                  from = v;
                  reload();
                }
              },
            ),
            ActionChip(
              label: Text(through == null ? '截止日期' : dateText(through!)),
              onPressed: () async {
                final v = await _date(context, through);
                if (v != null && mounted) {
                  through = v;
                  reload();
                }
              },
            ),
            if (filter.active || from != null || through != null)
              TextButton(
                onPressed: () {
                  filter = const LabelFilter();
                  from = through = null;
                  reload();
                },
                child: const Text('清除筛选'),
              ),
          ],
        ),
        FutureBuilder(
          future: rows,
          builder: (ctx, snap) {
            if (snap.hasError) {
              return TextButton(onPressed: reload, child: const Text('重试'));
            }
            if (snap.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final data = snap.requireData;
            return Column(
              children: [
                if (data.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text('没有符合条件的普通手记'),
                  ),
                for (final e in data.take(limit))
                  ListTile(
                    leading: e.media.where((m) => m.photo).isEmpty
                        ? null
                        : _thumb(e.media.firstWhere((m) => m.photo)),
                    title: Text(
                      _summary(e),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(dateText(e.note.wallTime)),
                    trailing: widget.single
                        ? const Icon(Icons.chevron_right)
                        : Icon(
                            picked.containsKey(e.id)
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                          ),
                    onTap: () {
                      if (widget.single) {
                        Navigator.pop(context, [e]);
                        return;
                      }
                      setState(() {
                        if (picked.remove(e.id) == null) picked[e.id] = e;
                      });
                    },
                  ),
                if (data.length > limit)
                  TextButton(
                    onPressed: () {
                      limit += 40;
                      reload();
                    },
                    child: const Text('加载更多'),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
