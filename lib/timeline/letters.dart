part of 'stories.dart';

class _Tide extends StatelessWidget {
  const _Tide(this.title, this.hint, {this.right = true});
  final String title, hint;
  final bool right;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: Stack(
      children: [
        Positioned.fill(child: CoverPanel('tide', tide: true, right: right)),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black87, Colors.transparent],
                stops: [0, .76],
              ),
            ),
          ),
        ),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 196),
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: const Color(0xffffe9c8),
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                hint,
                style: const TextStyle(color: Colors.white, height: 1.6),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class LettersPage extends StatefulWidget {
  const LettersPage(this.repo, {super.key, this.trash = false});
  final EntryRepository repo;
  final bool trash;
  @override
  State<LettersPage> createState() => _LettersState();
}

class _LettersState extends State<LettersPage> {
  EntryRepository get repo => widget.repo;
  late Future<List<Letter>> data = repo.letters(trash: widget.trash);
  bool busy = false;
  void refresh() => setState(() {
    data = repo.letters(trash: widget.trash);
  });
  Future<void> act(Future<void> Function() task) async {
    if (busy) return;
    busy = true;
    try {
      await task();
    } catch (_) {
      if (mounted) _error(context);
    } finally {
      busy = false;
      if (mounted) refresh();
    }
  }

  Future<void> read(Letter letter, DateTime today) async {
    if (letter.deleted) return;
    if (letter.sealed == null) {
      await _push<void>(context, WriteLetter(repo, id: letter.id));
      return;
    }
    if (letter.opened == null) {
      if (!letter.ready(today)) return;
      if (!await confirmAction(
        context,
        '一封来自 ${dateText(letter.sealed!)} 的信。现在拆开吗？',
        '拆开信件',
      )) {
        return;
      }
      if (!mounted) return;
      await repo.openLetter(letter.id, JournalDay.of(context));
    }
    if (mounted) await _push<void>(context, _Opened(repo, letter.id));
  }

  @override
  Widget build(BuildContext context) {
    final today = JournalDay.of(context), trash = widget.trash;
    return Scaffold(
      appBar: AppBar(
        title: Text(trash ? '胶囊回收站' : '时光胶囊'),
        actions: [
          if (!trash)
            IconButton(
              tooltip: '胶囊回收站',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => act(
                () => _push<void>(context, LettersPage(repo, trash: true)),
              ),
            ),
        ],
      ),
      floatingActionButton: trash
          ? null
          : FloatingActionButton.extended(
              label: const Text('写给未来'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () =>
                  act(() => _push<void>(context, WriteLetter(repo))),
            ),
      body: FutureBuilder(
        future: data,
        builder: (ctx, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(onPressed: refresh, child: const Text('重新读取')),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.requireData;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
            children: [
              if (!trash) const _Tide('退潮以后', '让今天的声音，漂到未来的某一天。'),
              const SizedBox(height: 18),
              if (list.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      trash ? '这里暂时没有信件' : '写封信给一年后的自己。\n到了约定的日子，再亲手拆开。',
                      textAlign: TextAlign.center,
                      style: const TextStyle(height: 1.9),
                    ),
                  ),
                ),
              for (final l in [
                ...list.where((l) => l.ready(today)),
                ...list.where((l) => !l.ready(today)),
              ])
                Card(
                  elevation: 0,
                  color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  child: ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                    leading: Icon(
                      l.sealed == null
                          ? Icons.edit_outlined
                          : l.opened != null
                          ? Icons.drafts_outlined
                          : l.ready(today)
                          ? Icons.mark_email_unread_outlined
                          : Icons.lock_clock_outlined,
                    ),
                    title: Text(
                      l.sealed == null
                          ? '草稿'
                          : l.opened != null
                          ? '已拆开'
                          : l.ready(today)
                          ? '今天可以拆信了'
                          : '封存中',
                    ),
                    subtitle: Text(
                      [
                        if (l.sealed != null) '${dateText(l.sealed!)} 封存',
                        '${dateText(l.due)} 约定拆信',
                        if (l.opened != null) '${dateText(l.opened!)} 已拆',
                      ].join('\n'),
                    ),
                    onTap:
                        trash ||
                            l.sealed != null &&
                                l.opened == null &&
                                !l.ready(today)
                        ? null
                        : () => act(() => read(l, today)),
                    trailing: PopupMenuButton<String>(
                      itemBuilder: (_) => [
                        if (trash)
                          const PopupMenuItem(
                            value: 'restore',
                            child: Text('恢复'),
                          ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(trash ? '永久删除' : '移入回收站'),
                        ),
                      ],
                      onSelected: (v) => act(() async {
                        if (v == 'restore') {
                          await repo.trashLetter(l.id, false);
                          return;
                        }
                        if (!await confirmAction(
                          context,
                          trash ? '永久删除这封信和独立副本？此操作无法撤销。' : '把这封信移入胶囊回收站？',
                          trash ? '永久删除' : '移入回收站',
                        )) {
                          return;
                        }
                        if (trash) {
                          await repo.purgeLetter(l.id);
                        } else {
                          await repo.trashLetter(l.id, true);
                        }
                      }),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Opened extends StatefulWidget {
  const _Opened(this.repo, this.id);
  final EntryRepository repo;
  final String id;
  @override
  State<_Opened> createState() => _OpenedState();
}

class _OpenedState extends State<_Opened> {
  late Future<LetterContent> data = widget.repo.letterContent(widget.id);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('来自过去的信')),
    body: FutureBuilder(
      future: data,
      builder: (ctx, snap) {
        if (snap.hasError) return const Center(child: Text('未能读取信件'));
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final d = snap.requireData;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(
              children: [
                Expanded(
                  child: MediaContent(
                    d.media,
                    header: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Tide(
                          '致${d.recipient.trim().isEmpty ? "未来的我" : d.recipient}',
                          '写于 ${dateText(d.letter.sealed!)}',
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 22,
                            horizontal: 8,
                          ),
                          child: SelectableText(
                            d.body,
                            style: const TextStyle(fontSize: 18, height: 1.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (d.reply != null)
                  ListTile(
                    leading: const Icon(Icons.reply),
                    title: Text(
                      _summary(d.reply!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: const Text('我的回信'),
                    onTap: () => _read(context, d.reply!),
                  )
                else
                  FilledButton.icon(
                    icon: const Icon(Icons.reply),
                    label: const Text('用一条普通手记回信'),
                    onPressed: () async {
                      try {
                        await _writeNote(
                          context,
                          widget.repo,
                          (entry) => widget.repo.replyLetter(widget.id, entry),
                        );
                        if (mounted) {
                          setState(() {
                            data = widget.repo.letterContent(widget.id);
                          });
                        }
                      } catch (_) {
                        if (context.mounted) _error(context);
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class WriteLetter extends StatefulWidget {
  const WriteLetter(this.repo, {super.key, this.id, this.source});
  final EntryRepository repo;
  final String? id;
  final Entry? source;
  @override
  State<WriteLetter> createState() => _WriteState();
}

class _WriteState extends State<WriteLetter> with WidgetsBindingObserver {
  EntryRepository get repo => widget.repo;
  late String? id = widget.id;
  final name = TextEditingController(text: '未来的我'),
      body = TextEditingController();
  DateTime due = letterDate(DateTime.now(), 12);
  List<MediaItem> media = [];
  int bytes = 0;
  PendingCapture? unfinished;
  Timer? timer;
  Future<void> writes = Future.value();
  bool busy = false, dirty = false, failed = false, loadFailed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.id != null || widget.source != null) {
      busy = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          if (widget.id != null) {
            await load();
          } else if (mounted) {
            await excerpt(widget.source!);
          }
        } catch (_) {
          if (mounted) {
            loadFailed = widget.id != null;
            _error(context);
          }
        } finally {
          if (mounted) setState(() => busy = false);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!busy && state == AppLifecycleState.inactive) persist();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    body.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final d = await repo.letterContent(id!);
    if (!mounted) return;
    name.text = d.recipient;
    body.text = d.body;
    due = d.letter.due;
    media = d.media;
    bytes = d.bytes;
  }

  void changed() {
    setState(() {
      dirty = true;
      failed = false;
    });
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 420), persist);
  }

  Future<void> persist({bool force = false}) {
    timer?.cancel();
    if (!dirty && !(force && id == null)) return writes;
    final recipient = name.text, text = body.text, date = due;
    dirty = false;
    writes = writes.then((_) async {
      try {
        id = await repo.writeLetter(recipient, text, date, id: id);
        if (mounted) setState(() => failed = false);
      } catch (_) {
        if (mounted) {
          setState(() {
            failed = true;
            dirty = true;
          });
        }
      }
    });
    return writes;
  }

  Future<void> run(Future<void> Function() task, {bool save = true}) async {
    if (busy || loadFailed) return;
    setState(() => busy = true);
    try {
      await persist(force: save);
      if (failed || !mounted) return;
      await task();
    } catch (error) {
      if (mounted) {
        _error(
          context,
          error is InsufficientSpace ? '手机空间不足，请腾出空间后再试' : '操作未完成，草稿仍可继续编辑',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> leave() async {
    if (busy) return;
    if (unfinished != null) {
      await resolveCapture(discard: true);
      if (!mounted || unfinished != null) return;
    }
    if (loadFailed) {
      Navigator.pop(context);
      return;
    }
    await run(() async {
      Navigator.pop(context);
    }, save: false);
    if (failed &&
        mounted &&
        await confirmAction(context, '未能保存最新内容。放弃未保存的更改？', '放弃更改') &&
        mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> capture(Capture kind) async {
    final op = await repo.beginCapture(kind, capsuleId: id!);
    try {
      if (!mounted) {
        await repo.discardCapture(op);
        return;
      }
      final files = await pickSource(context, op);
      if (files.isEmpty) {
        await repo.discardCapture(op);
        return;
      }
      await op.select(files);
    } catch (_) {
      await repo.discardCapture(op);
      rethrow;
    }
    unfinished = op;
    await commitPending(op);
  }

  Future<void> commitPending(PendingCapture op) async {
    await repo.commitCapture(op);
    unfinished = null;
    await load();
  }

  Future<void> resolveCapture({bool discard = false}) => run(() async {
    final op = unfinished;
    if (op == null) return;
    if (!discard) {
      await commitPending(op);
      return;
    }
    if (!await confirmAction(context, '放弃尚未保存的素材？其他草稿内容会保留。', '放弃素材')) return;
    await repo.discardCapture(op);
    unfinished = null;
  });

  Future<void> excerpt(Entry e) async {
    final assets = e.media.where((m) => !m.video).toList();
    final sizes = <String, int>{};
    for (final m in assets) {
      sizes[m.id] = await m.file.length();
    }
    if (!mounted) return;
    if (e.note.isEmpty && assets.isEmpty) {
      _error(context, '暂时只支持文字、照片和录音');
      return;
    }
    final selected = <String>{};
    bool text = !e.note.isEmpty;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: const Text('摘入时光胶囊'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!e.note.isEmpty)
                CheckboxListTile(
                  value: text,
                  onChanged: (v) => update(() => text = v!),
                  title: const Text('手记文字'),
                  subtitle: Text(
                    _summary(e),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              for (final (i, m) in assets.indexed)
                CheckboxListTile(
                  value: selected.contains(m.id),
                  onChanged: (v) => update(() {
                    if (v!) {
                      selected.add(m.id);
                    } else {
                      selected.remove(m.id);
                    }
                  }),
                  title: m.photo
                      ? _thumb(m)
                      : Text(
                          m.audioTitle.isNotEmpty
                              ? m.audioTitle
                              : '录音 ${i + 1} · ${durationText(Duration(milliseconds: m.durationMs ?? 0))}',
                        ),
                ),
              Text(
                '将新增 ${sizeText(selected.fold<int>(0, (n, k) => n + sizes[k]!))} 的独立副本。原件仍在手记中，删除或隐藏原件不影响信件。',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: text || selected.isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('确认摘入'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await persist(force: true);
    if (failed) return;
    await repo.excerpt(id!, e.id, selected, text: text);
    await load();
  }

  Future<void> preview() async {
    final today = DateUtils.dateOnly(JournalDay.of(context));
    if (!DateTime(due.year, due.month, due.day).isAfter(today)) {
      _error(context, '请选一个未来的日子');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('封好这封信？'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '致 ${name.text.trim().isEmpty ? "未来的我" : name.text.trim()}\n${dateText(due)} 可以拆开\n${media.length} 份附件 · ${sizeText(bytes)}',
            ),
            const Divider(),
            Text(body.text, maxLines: 6, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            const Text('仅保存在本机，不会发给他人。封存后不能编辑或改期。拆信日期以手机时间为准，调快系统日期可提前拆信。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('返回编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认封存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await repo.sealLetter(id!, JournalDay.of(context));
    if (mounted) {
      Navigator.pop(context);
      _error(context, '已封存，${dateText(due)} 再见');
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = JournalDay.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: leave,
          ),
          title: const Text('写给未来'),
          actions: [
            TextButton(
              onPressed:
                  busy ||
                      loadFailed ||
                      unfinished != null ||
                      body.text.trim().isEmpty && media.isEmpty
                  ? null
                  : () => run(preview),
              child: const Text('预览封存'),
            ),
          ],
        ),
        body: loadFailed
            ? const Center(child: Text('草稿读取失败，请返回重试'))
            : SafeArea(
                child: AbsorbPointer(
                  absorbing: busy,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
                    children: [
                      const _Tide('给未来的你', '有些话，留到那天再听。', right: false),
                      if (busy && ModalRoute.isCurrentOf(context) == true)
                        const LinearProgressIndicator(),
                      if (failed)
                        TextButton(
                          onPressed: () => persist(),
                          child: const Text('草稿保存失败，点此重试'),
                        )
                      else if (id != null && !dirty)
                        const Text('草稿已存至本机', style: TextStyle(fontSize: 12)),
                      TextField(
                        controller: name,
                        onChanged: (_) => changed(),
                        maxLength: 40,
                        decoration: const InputDecoration(
                          labelText: '写给谁（仅作称呼）',
                          counterText: '',
                        ),
                      ),
                      TextField(
                        controller: body,
                        onChanged: (_) => changed(),
                        minLines: 5,
                        maxLines: null,
                        style: const TextStyle(height: 1.75, fontSize: 17),
                        decoration: const InputDecoration(
                          hintText: '此刻，有什么想告诉未来的自己？',
                          border: InputBorder.none,
                        ),
                      ),
                      if (unfinished != null)
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('有素材未能保存'),
                            TextButton(
                              onPressed: resolveCapture,
                              child: const Text('重试'),
                            ),
                            TextButton(
                              onPressed: () => resolveCapture(discard: true),
                              child: const Text('放弃素材'),
                            ),
                          ],
                        )
                      else
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final (kind, icon, title) in [
                              (Capture.gallery, Icons.image_outlined, '相册'),
                              (
                                Capture.camera,
                                Icons.photo_camera_outlined,
                                '拍照',
                              ),
                              (Capture.voice, Icons.mic_none, '录音'),
                            ])
                              ActionChip(
                                avatar: Icon(icon, size: 18),
                                label: Text(title),
                                onPressed: () => run(() => capture(kind)),
                              ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.menu_book_outlined,
                                size: 18,
                              ),
                              label: const Text('摘录手记'),
                              onPressed: () => run(() async {
                                final v = await _push<List<Entry>>(
                                  context,
                                  _Picker(repo, single: true),
                                );
                                if (v != null) await excerpt(v.single);
                              }, save: false),
                            ),
                          ],
                        ),
                      for (final (i, m) in media.indexed)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: m.photo
                              ? _thumb(m)
                              : const Icon(Icons.mic_none),
                          title: Text('${m.photo ? "照片" : "录音"} ${i + 1}'),
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            builder: (_) => SafeArea(
                              child: MediaContent([
                                m,
                              ], header: const SizedBox.shrink()),
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: '移除附件',
                            icon: const Icon(Icons.close),
                            onPressed: () => run(() async {
                              if (await confirmAction(
                                context,
                                '从草稿中移除这个附件？',
                                '移除',
                              )) {
                                await repo.removeLetterAsset(id!, m.id);
                                await load();
                              }
                            }),
                          ),
                        ),
                      const Divider(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('约定拆信日'),
                        subtitle: Text(dateText(due)),
                        trailing: const Icon(Icons.calendar_month),
                        onTap: () async {
                          final d = await _date(
                            context,
                            due,
                            min: DateTime(
                              today.year,
                              today.month,
                              today.day + 1,
                            ),
                          );
                          if (d != null && mounted) {
                            due = d;
                            changed();
                          }
                        },
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final (n, label) in [
                            (1, '一个月后'),
                            (12, '一年后'),
                            (36, '三年后'),
                          ])
                            ChoiceChip(
                              selected: DateUtils.isSameDay(
                                letterDate(today, n),
                                due,
                              ),
                              label: Text(label),
                              onSelected: (_) {
                                due = letterDate(today, n);
                                changed();
                              },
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
}
