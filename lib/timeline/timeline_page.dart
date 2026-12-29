import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/journal.dart';
import 'capture.dart';
import 'editor.dart';
import 'media_widgets.dart';
import 'timeline_widgets.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage(this.repository, {super.key, this.trash = false});
  final EntryRepository repository;
  final bool trash;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

enum _Action { edit, append, trash, restore, purge }

class _TimelinePageState extends State<TimelinePage> {
  static const _page = 40;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _entries = <Entry>[];
  Timer? _debounce;
  bool _searching = false;
  bool _loading = true;
  bool _failed = false;
  bool _more = false;
  bool _draft = false;
  bool _openingEditor = false;
  bool _capturing = false;
  bool _pending = false;
  String? _progress;
  List<File>? _unwritten;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _reload();
    if (!widget.trash && widget.repository.hasStorage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _capture();
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _reload({bool append = false, bool reset = false}) async {
    _debounce?.cancel();
    final request = ++_request;
    if (reset && _scroll.hasClients) _scroll.jumpTo(0);
    final limit = append || reset || _entries.length < _page
        ? _page
        : _entries.length;
    setState(() {
      if (reset) _entries.clear();
      _loading = true;
      _failed = false;
    });
    try {
      final rows = await widget.repository.list(
        trash: widget.trash,
        query: _search.text,
        after: append ? _entries.last : null,
        limit: limit + 1,
      );
      final draft =
          !widget.trash && await widget.repository.draft(null) != null;
      if (!mounted || request != _request) return;
      setState(() {
        _draft = draft;
        if (!append) _entries.clear();
        _entries.addAll(rows.take(limit));
        _more = rows.length > limit;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching) {
      _search.clear();
      _reload(reset: true);
    }
  }

  void _message(String text, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _edit([Entry? entry]) async {
    if (_openingEditor) return;
    _openingEditor = true;
    try {
      final draft = await widget.repository.draft(entry?.id);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              NoteEditor(widget.repository, entry: entry, draft: draft),
        ),
      );
      if (!mounted) return;
      if (saved == true) {
        if (entry == null && _searching) {
          _search.clear();
          _searching = false;
        }
        _message('已保存到本机');
      }
      await _reload(reset: saved == true && entry == null);
    } catch (_) {
      if (mounted) _message('无法读取草稿，请重试');
    } finally {
      _openingEditor = false;
    }
  }

  Future<void> _choose([Entry? entry]) async {
    if (_capturing || _openingEditor) return;
    if (_pending) {
      _message('请先重试或放弃上次未保存的素材');
      return;
    }
    final source = await selectSource(
      context,
      append: entry != null,
      draft: _draft,
    );
    if (!mounted || source == null) return;
    if (source == Source.text) return _edit();
    await _capture(kind: source.kind, entry: entry);
  }

  // When called without a kind, resume the single persisted capture after a
  // restart or retry. A restored picker result always keeps the original target.
  Future<void> _capture({
    Capture? kind,
    Entry? entry,
    bool discard = false,
  }) async {
    if (_capturing) return;
    final repo = widget.repository;
    setState(() => _capturing = true);
    PendingCapture? op;
    try {
      if (kind == null) {
        try {
          await repo.resumePurges();
        } on FileSystemException {
          if (mounted) _message('部分临时文件暂时无法清理，下次启动会重试');
        }
        op = await repo.pendingCapture();
      } else {
        op = await repo.beginCapture(kind, entryId: entry?.id);
      }
      if (!mounted) return;
      if (op == null || discard) {
        if (op != null) await repo.discardCapture(op);
        _pending = false;
        _unwritten = null;
        return;
      }
      if (!await op.manifest.exists()) {
        if (!mounted) return;
        List<File> files;
        try {
          if (_unwritten != null) {
            files = _unwritten!;
          } else if (kind == null) {
            files = await recoverSource(op);
          } else {
            if (!mounted) return;
            files = await pickSource(context, op);
          }
        } on PlatformException {
          await repo.discardCapture(op);
          _pending = false;
          if (mounted) _message('无法获取素材，请检查系统相机、相册或权限设置');
          return;
        }
        if (files.isEmpty) {
          await repo.discardCapture(op);
          _pending = false;
          if (kind == null && mounted) _message('上次采集未完成，请重新选择素材');
          return;
        }
        _unwritten = files;
        await op.select(files);
        _unwritten = null;
      }
      if (mounted) setState(() => _progress = '正在保存素材…');
      await repo.commitCapture(
        op,
        progress: (done, total) {
          if (mounted) setState(() => _progress = '正在保存素材  $done / $total');
        },
      );
      _pending = false;
      if (!mounted) return;
      if (!op.append) {
        _search.clear();
        _searching = false;
      }
      await _reload(reset: !op.append);
      final saved = await repo.getEntry(op.entryId);
      if (mounted && saved != null) {
        _message(
          '${op.append ? '已追加到' : '已保存到'} ${dateText(saved.note.wallTime)} 的记录',
          action: SnackBarAction(
            label: '查看',
            onPressed: () {
              if (mounted) _detail(saved);
            },
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        _pending = op != null;
        _message('素材处理失败，请检查文件和剩余空间后重试');
      }
    } finally {
      if (mounted) {
        setState(() {
          _progress = null;
          _capturing = false;
        });
      }
    }
  }

  Future<void> _apply(Entry entry, _Action action) async {
    if (action == _Action.edit) return _edit(entry);
    if (action == _Action.append) return _choose(entry);
    final purge = action == _Action.purge;
    final trash = action == _Action.trash;
    if (purge &&
        !await confirmAction(context, '永久删除这条记录、素材和草稿？此操作无法撤销。', '永久删除')) {
      return;
    }
    if (!mounted) return;
    try {
      if (purge) {
        await widget.repository.purge(entry.id);
      } else {
        await widget.repository.setTrashed(entry.id, trash);
      }
      if (!mounted) return;
      _message(
        purge
            ? '已永久删除'
            : trash
            ? '已移入回收站'
            : '已恢复到时间线',
        action: trash
            ? SnackBarAction(
                label: '撤销',
                onPressed: () {
                  if (mounted) _apply(entry, _Action.restore);
                },
              )
            : null,
      );
      await _reload();
    } catch (_) {
      if (mounted) _message('操作失败，请重试');
    }
  }

  Future<void> _detail(Entry entry) async {
    final note = entry.note;
    final time = note.wallTime;
    final action = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${dateText(time)}  ${clockText(time)}',
                style: TextStyle(color: Theme.of(sheet).colorScheme.primary),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: MediaContent(
                  entry.media,
                  header: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (note.title.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              note.title,
                              style: Theme.of(sheet).textTheme.headlineSmall,
                            ),
                          ),
                        if (note.body.isNotEmpty)
                          Text(
                            note.body,
                            style: const TextStyle(fontSize: 17, height: 1.7),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Divider(),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: widget.trash ? '永久删除' : '移入回收站',
                    color: Theme.of(sheet).colorScheme.error,
                    onPressed: () => Navigator.pop(
                      sheet,
                      widget.trash ? _Action.purge : _Action.trash,
                    ),
                    icon: const Icon(Icons.delete_outline),
                  ),
                  if (!widget.trash)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(sheet, _Action.append),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('追加素材'),
                    ),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(
                      sheet,
                      widget.trash ? _Action.restore : _Action.edit,
                    ),
                    icon: Icon(
                      widget.trash ? Icons.restore : Icons.edit_outlined,
                      size: 18,
                    ),
                    label: Text(
                      widget.trash
                          ? '恢复'
                          : entry.hasDraft
                          ? '继续编辑'
                          : '编辑',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && action != null) await _apply(entry, action);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _searching) _toggleSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: widget.trash ? 0 : 22,
          title: _searching
              ? TextField(
                  autofocus: true,
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: '搜索标题和正文',
                    border: InputBorder.none,
                  ),
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 200),
                      () => _reload(reset: true),
                    );
                  },
                  onSubmitted: (_) => _reload(reset: true),
                )
              : widget.trash
              ? const Text('回收站')
              : Row(
                  children: [
                    Icon(
                      Icons.movie_filter_outlined,
                      size: 20,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'LIFE DIRECTOR',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.primary,
                            letterSpacing: 2.1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
          actions: [
            if (!widget.trash)
              IconButton(
                tooltip: _searching ? '关闭搜索' : '搜索',
                onPressed: _toggleSearch,
                icon: Icon(_searching ? Icons.close : Icons.search),
              ),
            if (!widget.trash && !_searching)
              IconButton(
                tooltip: '回收站',
                onPressed: () async {
                  ScaffoldMessenger.of(context).clearSnackBars();
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          TimelinePage(widget.repository, trash: true),
                    ),
                  );
                  if (mounted) _reload();
                },
                icon: const Icon(Icons.delete_outline),
              ),
            const SizedBox(width: 8),
          ],
        ),
        bottomNavigationBar: _progress != null
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const LinearProgressIndicator(),
                      const SizedBox(height: 6),
                      Text(_progress!),
                    ],
                  ),
                ),
              )
            : _pending
            ? SafeArea(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('有素材尚未保存'),
                    TextButton(
                      onPressed: () => _capture(),
                      child: const Text('重试'),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (await confirmAction(context, '放弃未保存的素材？', '放弃') &&
                            mounted) {
                          await _capture(discard: true);
                        }
                      },
                      child: const Text('放弃'),
                    ),
                  ],
                ),
              )
            : null,
        floatingActionButton: widget.trash || _capturing || _pending
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _choose(),
                icon: const Icon(Icons.add),
                label: Text(_draft ? '记录 · 有草稿' : '记录'),
              ),
        body: SafeArea(
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (!_searching && !widget.trash)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
                    child: Text(
                      '生活时间线',
                      style: theme.textTheme.headlineLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              if (_entries.isEmpty && !_loading && !_failed)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyTimeline(
                    trash: widget.trash,
                    searching: _search.text.trim().isNotEmpty,
                  ),
                ),
              SliverList.builder(
                itemCount: _entries.length,
                itemBuilder: (context, index) {
                  final entry = _entries[index];
                  final start =
                      index == 0 ||
                      !DateUtils.isSameDay(
                        entry.note.wallTime,
                        _entries[index - 1].note.wallTime,
                      );
                  return TimelineCard(
                    entry: entry,
                    showDate: start,
                    onTap: () {
                      if (!_capturing) _detail(entry);
                    },
                  );
                },
              ),
              if (_entries.isNotEmpty || _loading || _failed)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 100),
                    child: Center(
                      child: _loading
                          ? const CircularProgressIndicator()
                          : _failed
                          ? TextButton(
                              onPressed: () => _reload(),
                              child: const Text('读取失败，点击重试'),
                            )
                          : _more
                          ? TextButton(
                              onPressed: () => _reload(append: true),
                              child: const Text('更早的记录'),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
