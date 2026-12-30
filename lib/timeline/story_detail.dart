part of 'stories.dart';

class _Detail extends StatefulWidget {
  const _Detail(this.repo, this.id);
  final EntryRepository repo;
  final String id;
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  EntryRepository get repo => widget.repo;
  String get id => widget.id;
  @override
  void initState() {
    super.initState();
    repo.rememberStory(id);
  }

  late Future<StoryDetail> data = repo.storyDetail(id);
  bool busy = false;
  String filter = '全部';
  void reload() => setState(() {
    data = repo.storyDetail(id);
  });
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _error(context);
    } finally {
      if (mounted) {
        busy = false;
        reload();
      }
    }
  }

  Future<void> add(Story s) async {
    final selected = await _push<List<Entry>>(context, _Picker(repo, story: s));
    if (selected != null) await repo.addEntries(id, selected.map((e) => e.id));
  }

  Future<void> finish(Story s) async {
    final wish = s.kind == StoryKind.wish;
    DateTime day = DateTime.now();
    String closing = s.closing;
    bool first = false;
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text(wish ? '愿望实现了' : '写下尾声'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dayPicker(
                ctx,
                wish ? '实现日' : '完结日',
                day,
                (d) => update(() => day = d!),
                clear: false,
              ),
              TextFormField(
                initialValue: closing,
                maxLines: 4,
                minLines: 2,
                onChanged: (v) => closing = v,
                decoration: InputDecoration(
                  hintText: wish ? '此刻的感受（选填）' : '为这一章留几句话（选填）',
                ),
              ),
              if (wish)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('这也是人生第一次'),
                  subtitle: const Text('仅标记本次选定的手记'),
                  value: first,
                  onChanged: (v) => update(() => first = v!),
                ),
              if (DateUtils.dateOnly(
                day,
              ).isAfter(DateUtils.dateOnly(DateTime.now())))
                const Text('请选择今天或更早的一天'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            if (!DateUtils.dateOnly(
              day,
            ).isAfter(DateUtils.dateOnly(DateTime.now()))) ...[
              if (wish) ...[
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'old'),
                  child: const Text('关联已有手记'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'new'),
                  child: const Text('写一条手记'),
                ),
              ],
              FilledButton(
                onPressed: first ? null : () => Navigator.pop(ctx, 'only'),
                child: Text(wish ? '只标记实现' : '完结章节'),
              ),
            ],
          ],
        ),
      ),
    );
    if (!mounted || path == null) return;
    Future<void> done(String? entry) =>
        repo.finishStory(s, day, closing, entry: entry, first: first);
    if (path == 'new') {
      await _writeNote(context, repo, done);
    } else if (path == 'old') {
      final v = await _push<List<Entry>>(context, _Picker(repo, single: true));
      if (v != null) await done(v.single.id);
    } else {
      await done(null);
    }
  }

  Future<void> pickPhoto(StoryDetail detail) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              title: const Text('恢复默认'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            if (detail.photos.isEmpty)
              const Text('添加带照片的手记后即可选择。仅手动查看的照片不参与封面。'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in detail.photos)
                  InkWell(
                    onTap: () => Navigator.pop(ctx, m.id),
                    child: SizedBox.square(
                      dimension: 94,
                      child: Cover(m, width: 260),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (id != null) await repo.storyCover(widget.id, id.isEmpty ? null : id);
  }

  Widget header(StoryDetail d) {
    final s = d.story, theme = Theme.of(context), c = theme.colorScheme;
    final person = s.kind == StoryKind.person;
    final photo =
        d.photos.where((m) => m.id == s.coverId).firstOrNull ??
        (person ? null : d.photos.firstOrNull);
    if (person) {
      return Column(
        children: [
          InkWell(
            onTap: () => run(() => pickPhoto(d)),
            child: CircleAvatar(
              radius: 48,
              backgroundImage: photo == null ? null : FileImage(photo.file),
              child: photo == null
                  ? Text(
                      s.title.characters.first,
                      style: theme.textTheme.headlineLarge,
                    )
                  : null,
            ),
          ),
          TextButton(
            onPressed: () => run(() => pickPhoto(d)),
            child: const Text('选择头像'),
          ),
          Text(s.title, style: theme.textTheme.headlineSmall),
          if (s.intro.isNotEmpty) Text(s.intro),
          if (s.start != null) Text('初识于 ${dateText(s.start!)}'),
          if (d.entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '最早一起记录的那天 · ${dateText(d.entries.first.note.wallTime)}',
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (s.manual) Text('仅手动查看', style: TextStyle(color: c.primary)),
        ],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        children: [
          Positioned.fill(
            child: photo != null
                ? Cover(photo, width: 1000)
                : CustomPaint(
                    painter: Dusk(
                      theme.brightness == Brightness.dark,
                      seed: s.id.hashCode % 75,
                    ),
                  ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black26, Colors.black87],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.status,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    IconButton(
                      tooltip: '选择封面',
                      color: Colors.white,
                      onPressed: () => run(() => pickPhoto(d)),
                      icon: const Icon(Icons.image_outlined),
                    ),
                  ],
                ),
                const SizedBox(height: 36),
                Text(
                  s.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                  ),
                ),
                if (s.start != null || s.end != null)
                  Text(
                    [
                      if (s.start != null) dateText(s.start!),
                      if (s.end != null)
                        '${s.kind == StoryKind.wish ? "期待 " : "至 "}${dateText(s.end!)}',
                    ].join('  '),
                    style: const TextStyle(color: Colors.white70, height: 2),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget row(StoryDetail d, Entry e) {
    final s = d.story,
        highlight = d.highlights.contains(e.id),
        person = s.kind == StoryKind.person;
    final photo = e.media.where((m) => m.photo).firstOrNull;
    final voices = e.media.where((m) => m.audio).toList();
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          ListTile(
            leading: photo != null ? _thumb(photo) : null,
            title: Text(
              _summary(e),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                dateText(e.note.wallTime),
                if (highlight) s.kind == StoryKind.chapter ? '里程碑' : '实现这天',
                if (e.firstTime) '第一次',
              ].join(' · '),
            ),
            onTap: () => _read(context, e),
            trailing: PopupMenuButton<String>(
              onSelected: (action) => run(() async {
                if (action == 'remove' &&
                    await confirmAction(context, '从这里移除关联？原手记和附件会保留。', '移除')) {
                  await repo.unlink(id, e.id);
                }
                if (action == 'mark') {
                  await repo.milestone(id, e.id, !highlight);
                }
              }),
              itemBuilder: (_) => [
                if (s.kind == StoryKind.chapter)
                  PopupMenuItem(
                    value: 'mark',
                    child: Text(highlight ? '取消里程碑' : '设为里程碑'),
                  ),
                const PopupMenuItem(value: 'remove', child: Text('解除关联')),
              ],
            ),
          ),
          if (person)
            for (final (i, m) in voices.indexed)
              if (filter != '原声' || d.voices.contains(m.id))
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Column(
                    children: [
                      CheckboxListTile(
                        value: d.voices.contains(m.id),
                        contentPadding: EdgeInsets.zero,
                        onChanged: (v) =>
                            run(() => repo.attributeVoice(id, e.id, m.id, v!)),
                        title: Text(
                          m.audioTitle.isEmpty ? '录音 ${i + 1}' : m.audioTitle,
                        ),
                        subtitle: Text('收进「${s.title}」的原声'),
                      ),
                      MediaContent(
                        [m],
                        key: ValueKey(m.id),
                        header: const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (ctx, snap) {
      if (!snap.hasData) {
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: snap.hasError
                ? TextButton(onPressed: reload, child: const Text('重新读取'))
                : const CircularProgressIndicator(),
          ),
        );
      }
      final d = snap.requireData,
          s = d.story,
          person = s.kind == StoryKind.person,
          wish = s.kind == StoryKind.wish;
      final rows = d.entries
          .where(
            (e) => switch (filter) {
              '里程碑' => d.highlights.contains(e.id),
              '第一次' => e.firstTime,
              '原声' => e.media.any((m) => d.voices.contains(m.id)),
              _ => true,
            },
          )
          .toList();
      return Scaffold(
        appBar: AppBar(
          title: Text(s.kind.label),
          actions: [
            IconButton(
              tooltip: '编辑',
              onPressed: () => run(() async {
                await _editStory(context, repo, s.kind, s);
              }),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: '删除故事',
              onPressed: () async {
                if (await confirmAction(
                  context,
                  '删除「${s.title}」和关联？手记及附件会保留。',
                  '删除',
                )) {
                  try {
                    await repo.deleteStory(id);
                    if (context.mounted) Navigator.pop(context);
                  } catch (_) {
                    if (context.mounted) _error(context);
                  }
                }
              },
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: busy,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 44),
            children: [
              header(d),
              if (!person && s.intro.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(s.intro, style: const TextStyle(height: 1.75)),
                ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => run(() => add(s)),
                    icon: const Icon(Icons.add),
                    label: const Text('添加已有手记'),
                  ),
                  OutlinedButton(
                    onPressed: () => run(
                      () => _writeNote(
                        context,
                        repo,
                        (entry) => repo.addEntries(id, [entry]),
                      ),
                    ),
                    child: Text(wish ? '记一点进展' : '写一条手记'),
                  ),
                  if (!person) ...[
                    if (s.finished == null && !s.paused)
                      FilledButton(
                        onPressed: () => run(() => finish(s)),
                        child: Text(wish ? '实现了' : '写下尾声'),
                      ),
                    if (wish && s.finished == null && !s.paused)
                      TextButton(
                        onPressed: () =>
                            run(() => repo.reopenStory(id, pause: true)),
                        child: const Text('暂时搁置'),
                      ),
                    if (s.finished != null || s.paused)
                      TextButton(
                        onPressed: () => run(() => repo.reopenStory(id)),
                        child: Text(
                          s.paused
                              ? '重新开始'
                              : wish
                              ? '撤销实现'
                              : '重开章节',
                        ),
                      ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              if (!wish)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final option
                        in person ? ['全部', '第一次', '原声'] : ['全部', '里程碑'])
                      ChoiceChip(
                        label: Text(option),
                        selected: filter == option,
                        onSelected: (_) => setState(() => filter = option),
                      ),
                  ],
                ),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 38),
                  child: Text(
                    filter == '原声'
                        ? '回到「全部」，勾选属于这位人物的录音。'
                        : filter == '里程碑'
                        ? '从手记右侧的菜单标记里程碑。'
                        : filter == '第一次'
                        ? '还没有共同记录的第一次。'
                        : '从一条手记开始，留住这段故事。',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final e in rows) row(d, e),
              if (s.finished != null) ...[
                const Divider(height: 32),
                Text(
                  '${wish ? "愿望实现" : "尾声"}  ·  ${dateText(s.finished!)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(s.closing, style: const TextStyle(height: 1.8)),
              ],
            ],
          ),
        ),
      );
    },
  );
}
