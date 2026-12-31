import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/journal.dart';
import 'capture.dart';
import 'album_page.dart';
import '../style.dart';
import '../preferences.dart';
import 'calendar.dart';
import 'memories.dart';
import 'moods.dart';
import 'sounds.dart';
import 'stories.dart';
import 'statistics_page.dart';
import 'storage_page.dart';
import 'inspiration.dart';
import 'backup_page.dart';
import 'editor.dart';
import 'media_widgets.dart';
import 'organize_page.dart';
import 'timeline_widgets.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage(
    this.repository, {
    super.key,
    this.trash = false,
    this.collection,
    this.anniversary = false,
  });
  final Collection? collection;
  final bool anniversary;
  final EntryRepository repository;
  final bool trash;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

enum _Menu {
  private,
  anniversary,
  statistics,
  space,
  trash,
  backup,
  inspiration,
  settings,
}

enum _Action {
  favorite,
  firstTime,
  privacy,
  traits,
  edit,
  append,
  trash,
  restore,
  purge,
  organize,
  attachments,
  link,
  letter,
}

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
  LabelFilter _filter = const LabelFilter();

  bool _month = false;
  DateTime? _selected;
  late DateTime _today;
  bool _cinema = false;
  bool _stories = false, _due = false;
  Future<void> _letters({bool write = false, Entry? source}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => write
            ? WriteLetter(widget.repository, source: source)
            : LettersPage(widget.repository),
      ),
    );
    if (mounted) await _reload();
  }

  int _position = 0;
  FilmWindow? _window;
  Map<int, DayPreview> _days = {};
  DateTime get _focus => _selected ?? _today;

  bool get _main =>
      widget.collection == null && !widget.trash && !widget.anniversary;
  int _anniversaries = 0;
  bool _hidden = true;
  BackupStatus? _protection;
  int? _available;
  bool _snooze = false;
  int _step = 0;
  bool get _front =>
      _main && !_cinema && !_searching && !_filter.active && _selected == null;
  Future<void> _readPrompt(DateTime today) async {
    final hidden = await widget.repository.inspirationHidden(today);
    if (mounted && _today == today) setState(() => _hidden = hidden);
  }

  Future<void> _hide(bool hidden) async {
    setState(() => _hidden = hidden);
    try {
      await widget.repository.hideInspiration(hidden ? _today : null);
    } catch (_) {
      if (mounted) _message('偏好设置未能保存到本机');
    }
  }

  Future<void> _menu(_Menu choice) async {
    if (_capturing || _openingEditor) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    final repo = widget.repository;
    switch (choice) {
      case _Menu.private:
        final prefs = PreferencesScope.of(context)!;
        if (!await prefs.verify()) {
          if (mounted) _message('未通过验证，请先设置并验证手机安全锁屏');
          return;
        }
        if (!mounted) return;
        try {
          await prefs.protectPrivate(true);
          if (!mounted) return;
          final route = MaterialPageRoute<void>(
            builder: (_) => TimelinePage(repo, collection: Collection.private),
          );
          await Navigator.push<void>(context, route);
          await route.completed;
        } catch (_) {
          if (mounted) _message('未能打开私密记录');
        } finally {
          if (prefs.privatePage) await prefs.protectPrivate(false);
        }
        break;
      case _Menu.settings:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const SettingsPage()),
        );
        if (!mounted) return;
        _snooze = false;
        break;
      case _Menu.inspiration:
        _home();
        _filter = const LabelFilter();
        await _hide(false);
        break;
      case _Menu.statistics:
        final date = await Navigator.push<DateTime>(
          context,
          MaterialPageRoute(builder: (_) => StatisticsPage(repo, _focus)),
        );
        if (date == null || !mounted) return;
        _home();
        _filter = const LabelFilter();
        _selected = date;
        break;
      case _Menu.anniversary:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => TimelinePage(repo, anniversary: true),
          ),
        );
        break;
      case _Menu.space:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => StoragePage(repo)),
        );
        break;
      case _Menu.trash:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => TimelinePage(repo, trash: true)),
        );
        break;
      case _Menu.backup:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => BackupPage(repo)),
        );
        if (!mounted) return;
        _filter = const LabelFilter();
        _home();
        _position = 0;
        _days = {};
        _protection = null;
        break;
    }
    if (!mounted) return;
    _window = null;
    await _reload(
      reset:
          choice == _Menu.statistics ||
          choice == _Menu.backup ||
          choice == _Menu.inspiration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final today = JournalDay.of(context);
    if (!_started || !DateUtils.isSameDay(_today, today)) {
      _today = today;
      _snooze = false;
      _step = 0;
      if (_main) _readPrompt(today);
      _started = true;
      _reload();
    }
  }

  bool _started = false;

  void _home() {
    _stories = false;
    _month = false;
    _selected = null;
    _cinema = false;
    _searching = false;
    _search.clear();
  }

  void _pickDay(DateTime d) {
    _selected = !_month && DateUtils.isSameDay(d, _selected) ? null : d;
    _reload(reset: true);
  }

  void _toggleMonth() {
    _month = !_month;
    if (_month) {
      _selected ??= _today;
    } else {
      _selected = null;
    }
    _reload(reset: true);
  }

  void _browse(int index) {
    _cinema = true;
    _position = index;
    _reload();
  }

  @override
  void initState() {
    super.initState();
    if (_main && widget.repository.hasStorage) {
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
      if (_cinema) {
        final window = await widget.repository.memories(_position);
        if (!mounted || request != _request) return;
        final draft = await widget.repository.draft(null);
        if (!mounted || request != _request) return;
        setState(() {
          _window = window;
          _position = window.index;
          _loading = false;
          _draft = draft != null;
        });
        return;
      }
      final rows = widget.anniversary
          ? await widget.repository.anniversaries(
              _today,
              after: append ? _entries.last : null,
              limit: limit + 1,
            )
          : await widget.repository.list(
              day: _selected,
              trash: widget.trash,
              collection: widget.collection,
              query: _search.text,
              filter: _filter,
              after: append ? _entries.last : null,
              limit: limit + 1,
            );
      if (!mounted || request != _request) return;
      final due = _front && !append
          ? await widget.repository.dueLetter(_today)
          : _due;
      final anniversaries = _front && !append
          ? await widget.repository.anniversaryCount(_today)
          : _anniversaries;
      final days = !_main || append || _searching
          ? _days
          : await widget.repository.monthDays(_focus);
      final draft = _main && await widget.repository.draft(null) != null;
      if (_front && !append && widget.repository.hasStorage) {
        _updateProtection(request);
      }
      if (!mounted || request != _request) return;
      setState(() {
        _days = days;
        _anniversaries = anniversaries;
        _due = due;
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

  Future<void> _updateProtection(int request) async {
    try {
      final status = await widget.repository.backupStatus();
      final free = await availableBytes();
      if (mounted && request == _request) {
        setState(() {
          _protection = status;
          _available = free;
        });
      }
    } catch (_) {
      // Optional guidance must never block the timeline.
    }
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (_searching && (_month || _selected != null || _cinema)) {
      _selected = null;
      _month = false;
      _cinema = false;
      _reload(reset: true);
    }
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
        if (entry == null) {
          _home();
          _filter = const LabelFilter();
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
    if (source == Source.letter) return _letters(write: true);
    if (source == Source.text) return _edit();
    await _capture(kind: source.kind, entry: entry);
  }

  // When called without a kind, resume the single persisted capture after a
  // restart or retry. A restored picker result always keeps the original target.
  Future<void> _capture({
    Capture? kind,
    String? prompt,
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
            files = await pickSource(context, op, prompt: prompt);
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
      if (op.kind == Capture.album) {
        if (!await op.plan.exists()) {
          if (mounted) setState(() => _progress = '正在整理拍摄日期…');
          final plan = await repo.previewAlbum(
            op,
            progress: (n, total) {
              if (mounted) setState(() => _progress = '正在核对照片  $n / $total');
            },
          );
          if (!mounted) return;
          final ok = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => AlbumPage(repo, plan)),
          );
          if (ok != true) {
            await repo.discardCapture(op);
            _pending = false;
            return;
          }
          await repo.confirmAlbum(op, plan);
        }
        final count = await repo.importAlbum(
          op,
          progress: (n, total) {
            if (mounted) setState(() => _progress = '正在导入照片  $n / $total');
          },
        );
        _pending = false;
        if (!mounted) return;
        _home();
        _filter = const LabelFilter();
        _search.clear();
        await _reload(reset: true);
        if (mounted) _message('已按日期整理 $count 张照片');
        return;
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
      if (op.capsuleId != null) {
        _message('素材已放回时光胶囊草稿');
        await _reload();
        return;
      }
      if (!op.append) {
        _home();
        _filter = const LabelFilter();
        _search.clear();
        _searching = false;
      }
      await _reload(reset: !op.append);
      final saved = await repo.getEntry(
        op.entryId,
        private: entry?.private ?? false,
      );
      if (mounted && saved != null) {
        if (saved.private) {
          _message('已追加到私密记录');
          return;
        }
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
    } catch (error) {
      if (mounted) {
        _pending = op != null;
        _message(
          error is InsufficientSpace
              ? '保存需预留 ${sizeText(error.requiredBytes)}，手机仅剩 ${sizeText(error.free)}，请腾出空间后重试'
              : '素材处理失败，请检查文件和剩余空间后重试',
        );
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

  Future<void> _organize([Entry? entry]) async {
    ScaffoldMessenger.of(context).clearSnackBars();
    final result = await Navigator.push<LabelFilter>(
      context,
      MaterialPageRoute(
        builder: (_) => OrganizePage(
          widget.repository,
          entry == null
              ? _filter
              : LabelFilter(category: entry.category, tags: entry.tags),
          entry: entry?.id,
          private: entry?.private ?? false,
        ),
      ),
    );
    if (!mounted) return;
    if (entry == null && result != null) {
      _filter = result;
    } else if (_filter.active) {
      final categories = await widget.repository.labels(LabelKind.category);
      final tags = await widget.repository.labels(LabelKind.tag);
      if (!mounted) return;
      _filter = LabelFilter(
        category: categories
            .where((c) => c.id == _filter.category?.id)
            .firstOrNull,
        tags: tags.where((t) => _filter.tags.any((s) => s.id == t.id)).toList(),
      );
    }
    await _reload(reset: entry == null);
  }

  Future<void> _apply(Entry entry, _Action action) async {
    if (action == _Action.link) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => LinkStories(widget.repository, entry),
        ),
      );
      if (mounted) await _reload();
      return;
    }
    if (action == _Action.letter) return _letters(write: true, source: entry);
    if (action == _Action.favorite ||
        action == _Action.firstTime ||
        action == _Action.privacy ||
        action == _Action.traits) {
      final repo = widget.repository;
      try {
        if (action == _Action.privacy) {
          final prefs = PreferencesScope.of(context);
          if (prefs == null) return;
          if (!await confirmAction(
            context,
            entry.private
                ? '恢复到普通时间线、回忆与统计？'
                : '仅从「更多 → 私密记录」验证后查看。所有附件一起隐藏，仍包含在完整备份中。本机文件未额外加密。故事名称和已摘入胶囊的副本仍会保留。',
            '确认',
          )) {
            return;
          }
          if (!mounted) return;
          if (!entry.private && !await prefs.verify()) {
            if (mounted) _message('请先设置并验证手机安全锁屏');
            return;
          }
          if (!mounted) return;
          ScaffoldMessenger.of(context).clearSnackBars();
          await repo.mark(entry.id, private: !entry.private);
        } else if (action == _Action.traits) {
          final traits = await pickTraits(context, entry.traits);
          if (traits == null) return;
          await repo.mark(entry.id, traits: traits);
        } else if (action == _Action.favorite) {
          await repo.mark(entry.id, favorite: !entry.favorite);
        } else {
          await repo.mark(entry.id, firstTime: !entry.firstTime);
        }
        if (mounted) {
          if (action == _Action.privacy) {
            setState(() {
              _filter = const LabelFilter();
              _window = null;
              _days = {};
              _entries.clear();
            });
          }
          await _reload();
        }
      } catch (_) {
        if (mounted) _message('标记未能保存');
      }
      return;
    }
    if (action == _Action.organize) return _organize(entry);
    if (action == _Action.attachments) {
      ScaffoldMessenger.of(context).clearSnackBars();
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => AttachmentsPage(widget.repository, entry),
        ),
      );
      if (mounted) await _reload();
      return;
    }
    if (action == _Action.edit) return _edit(entry);
    if (action == _Action.append) return _choose(entry);
    final purge = action == _Action.purge;
    final trash = action == _Action.trash;
    if (purge &&
        !await confirmAction(
          context,
          '永久删除这条记录、素材和草稿？胶囊中独立保存的副本不受影响。此操作无法撤销。',
          '永久删除',
        )) {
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
            : entry.private
            ? '已恢复到私密记录'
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

  Future<void> _collection(Collection c) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TimelinePage(widget.repository, collection: c),
      ),
    );
    if (mounted) {
      setState(() => _window = null);
      await _reload();
    }
  }

  Future<void> _sounds() async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => SoundsPage(widget.repository)),
    );
    if (!mounted || id == null) return;
    final entry = await widget.repository.getEntry(id);
    if (mounted && entry != null) await _detail(entry);
  }

  Future<void> _detail(Entry entry) async {
    ScaffoldMessenger.of(context).clearSnackBars();
    final note = entry.note;
    final time = note.wallTime;
    final action = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${dateText(time)}  ${clockText(time)}',
                      style: TextStyle(
                        color: Theme.of(sheet).colorScheme.primary,
                      ),
                    ),
                  ),
                  if (!widget.trash) ...[
                    IconButton(
                      color: entry.favorite
                          ? Theme.of(sheet).colorScheme.primary
                          : null,
                      tooltip: entry.favorite ? '取消珍藏' : '珍藏',
                      icon: Icon(
                        entry.favorite
                            ? Icons.favorite
                            : Icons.favorite_outline,
                      ),
                      onPressed: () => Navigator.pop(sheet, _Action.favorite),
                    ),
                    PopupMenuButton<_Action>(
                      tooltip: '手记标记',
                      onSelected: (a) => Navigator.pop(sheet, a),
                      itemBuilder: (_) => [
                        if (!entry.private)
                          const PopupMenuItem(
                            value: _Action.letter,
                            child: Text('摘入时光胶囊'),
                          ),
                        PopupMenuItem(
                          value: _Action.firstTime,
                          child: Text(entry.firstTime ? '取消人生第一次' : '标记为人生第一次'),
                        ),
                        const PopupMenuItem(
                          value: _Action.traits,
                          child: Text('心情与状态'),
                        ),
                        PopupMenuItem(
                          value: _Action.privacy,
                          child: Text(entry.private ? '取消私密' : '设为私密'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: MediaContent(
                  entry.media,
                  header: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (entry.firstTime ||
                            entry.traits.description.isNotEmpty)
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (entry.firstTime) const Text('人生第一次  '),
                              for (final m in entry.traits.moods) MoodIcon(m),
                              Text(entry.traits.description),
                            ],
                          ),
                        if (entry.labels.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              entry.labels,
                              style: TextStyle(
                                color: Theme.of(sheet).colorScheme.primary,
                              ),
                            ),
                          ),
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
              const SizedBox(height: 8),
              const Divider(height: 1),
              if (!widget.trash)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: () => Navigator.pop(sheet, _Action.organize),
                      icon: const Icon(Icons.sell_outlined, size: 18),
                      label: const Text('分类与标签'),
                    ),
                    if (!entry.private)
                      TextButton.icon(
                        onPressed: () => Navigator.pop(sheet, _Action.link),
                        icon: const Icon(Icons.link, size: 18),
                        label: const Text('关联'),
                      ),
                    if (entry.media.isNotEmpty || entry.hasRemoved)
                      TextButton.icon(
                        onPressed: () =>
                            Navigator.pop(sheet, _Action.attachments),
                        icon: const Icon(Icons.attach_file, size: 18),
                        label: const Text('管理附件'),
                      ),
                  ],
                ),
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
    final root = _main && !_searching;
    final idea =
        _front && !_hidden && (PreferencesScope.of(context)?.ideas ?? true)
        ? Inspiration(
            idea: promptFor(_today, _step),
            onNext: () => setState(() => _step++),
            onHide: () => _hide(true),
            onCapture: _capturing || _pending || _openingEditor
                ? null
                : (kind) => _capture(
                    kind: kind,
                    prompt: promptFor(_today, _step).text,
                  ),
          )
        : null;
    return PopScope(
      canPop: !_searching && !_cinema && _selected == null,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (_searching) {
          _toggleSearch();
        } else {
          _home();
          _reload(reset: true);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: !_main ? 0 : 20,
          title: _searching
              ? TextField(
                  autofocus: true,
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: '搜索文字、分类或标签',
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
              : widget.anniversary
              ? const Text('那年今日')
              : widget.trash
              ? Text(widget.collection == Collection.private ? '私密回收站' : '回收站')
              : widget.collection != null
              ? Text(widget.collection!.title)
              : _cinema
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 18,
                    children: [
                      for (final story in [false, true])
                        Semantics(
                          selected: _stories == story,
                          child: TextButton(
                            onPressed: () => setState(() => _stories = story),
                            style: TextButton.styleFrom(
                              foregroundColor: _stories == story
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: const Size(48, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  story ? '故事' : '放映厅',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: _stories == story
                                        ? colors.onSurface
                                        : colors.onSurfaceVariant,
                                    fontWeight: _stories == story
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  height: 3,
                                  width: _stories == story ? 23 : 0,
                                  decoration: BoxDecoration(
                                    color: colors.primary,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              : const Row(
                  children: [
                    LifeMark(),
                    SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Life Director',
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontStyle: FontStyle.italic,
                            fontSize: 19,
                            letterSpacing: -.45,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
          actions: [
            if (widget.collection == Collection.private && !widget.trash)
              IconButton(
                tooltip: '私密回收站',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TimelinePage(
                        widget.repository,
                        trash: true,
                        collection: Collection.private,
                      ),
                    ),
                  );
                  if (mounted) await _reload();
                },
              ),
            if (root && !_cinema)
              IconButton(
                tooltip: '分类与标签',
                onPressed: _capturing ? null : () => _organize(),
                icon: Icon(
                  Icons.tune,
                  color: _filter.active ? colors.primary : null,
                ),
              ),
            if (_main)
              IconButton(
                tooltip: _searching ? '关闭搜索' : '搜索',
                onPressed: _toggleSearch,
                icon: Icon(_searching ? Icons.close : Icons.search),
              ),
            if (root && !_cinema)
              IconButton(
                tooltip: '记录统计',
                icon: const Icon(Icons.bar_chart_rounded),
                onPressed: _capturing ? null : () => _menu(_Menu.statistics),
              ),
            if (root)
              PopupMenuButton<_Menu>(
                tooltip: '更多',
                enabled: !_capturing,
                onSelected: _menu,
                itemBuilder: (_) => [
                  for (final option in [
                    (_Menu.anniversary, Icons.history_rounded, '那年今日'),
                    if (_cinema)
                      (_Menu.statistics, Icons.bar_chart_rounded, '记录统计'),
                    if (PreferencesScope.of(context) != null)
                      (_Menu.private, Icons.lock_outline, '私密记录'),
                    (_Menu.space, Icons.storage_outlined, '存储空间'),
                    (_Menu.trash, Icons.delete_outline, '回收站'),
                    if (widget.repository.hasStorage)
                      (_Menu.backup, Icons.shield_outlined, '数据与备份'),
                    if (PreferencesScope.of(context) != null)
                      (_Menu.settings, Icons.tune_rounded, '偏好与隐私'),
                    if (_hidden &&
                        (PreferencesScope.of(context)?.ideas ?? true))
                      (
                        _Menu.inspiration,
                        Icons.auto_awesome_outlined,
                        '显示今日灵感',
                      ),
                  ])
                    PopupMenuItem(
                      value: option.$1,
                      enabled:
                          !_pending ||
                          option.$1 == _Menu.statistics ||
                          option.$1 == _Menu.settings ||
                          option.$1 == _Menu.inspiration,
                      child: Row(
                        children: [
                          Icon(option.$2, size: 20),
                          const SizedBox(width: 12),
                          Text(option.$3),
                        ],
                      ),
                    ),
                ],
              ),
            const SizedBox(width: 6),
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
            : !root
            ? null
            : Material(
                color: colors.surface,
                child: SafeArea(
                  top: false,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: colors.outlineVariant),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _Tab('手记', Icons.menu_book_rounded, !_cinema, () {
                          _home();
                          _reload(reset: true);
                        }),
                        Flexible(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                              minimumSize: const Size(116, 46),
                              elevation: 2,
                              shadowColor: colors.primary.withAlpha(100),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            onPressed: _capturing ? null : () => _choose(),
                            icon: const Icon(Icons.add, size: 24),
                            label: Text(
                              _draft ? '记录 · 有草稿' : '记录',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        _Tab('回忆', Icons.movie_outlined, _cinema, () {
                          if (!_cinema) _browse(_position);
                        }),
                      ],
                    ),
                  ),
                ),
              ),
        body: _cinema
            ? _stories
                  ? StoriesHome(widget.repository, () {
                      if (!mounted) return;
                      // People may now be marked for manual viewing only.
                      _window = null;
                      _days = {};
                      _reload();
                    })
                  : _failed
                  ? Center(
                      child: TextButton(
                        onPressed: () => _browse(_position),
                        child: const Text('读取失败，点击重试'),
                      ),
                    )
                  : _window == null
                  ? const Center(child: CircularProgressIndicator())
                  : MemoryCenter(
                      favorite: () => _collection(Collection.favorites),
                      firsts: () => _collection(Collection.firsts),
                      sounds: _sounds,
                      today: () => _menu(_Menu.anniversary),
                      child: Memories(
                        window: _window!,
                        onSelect: _browse,
                        onOpen: (entry) {
                          if (!_capturing && !_loading) _detail(entry);
                        },
                      ),
                    )
            : SafeArea(
                child: CustomScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    if (root)
                      SliverToBoxAdapter(
                        child: JournalCalendar(
                          focus: _focus,
                          month: _month,
                          selected: _selected != null,
                          days: _days,
                          onDay: _pickDay,
                          onMonth: _pickDay,
                          toggle: _toggleMonth,
                          photos: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  PhotoWall(widget.repository, _focus),
                            ),
                          ),
                        ),
                      ),
                    if (_front &&
                        _available != null &&
                        _available! < 512 * 1024 * 1024)
                      SliverToBoxAdapter(
                        child: ListTile(
                          leading: Icon(
                            Icons.sd_storage_outlined,
                            color: colors.error,
                          ),
                          title: Text('手机仅剩 ${sizeText(_available!)}'),
                          subtitle: const Text('拍摄或导入前请检查存储空间'),
                          onTap: _capturing || _pending
                              ? null
                              : () => _menu(_Menu.space),
                        ),
                      ),
                    if (_front &&
                        !_snooze &&
                        (_protection?.reminderDue(
                              _today,
                              PreferencesScope.of(context)?.days ?? 7,
                            ) ??
                            false))
                      SliverToBoxAdapter(
                        child: ListTile(
                          leading: Icon(
                            Icons.shield_outlined,
                            color: colors.primary,
                          ),
                          title: Text(
                            _protection!.last == null
                                ? '给第一批回忆留份备份'
                                : '有新变化，记得备份手记',
                          ),
                          subtitle: const Text('导出加密文件，另存到电脑'),
                          onTap: _capturing || _pending
                              ? null
                              : () => _menu(_Menu.backup),
                          trailing: IconButton(
                            tooltip: '稍后提醒',
                            onPressed: () => setState(() => _snooze = true),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                      ),
                    if (_front && _due)
                      SliverToBoxAdapter(
                        child: ListTile(
                          leading: Icon(
                            Icons.mail_outline,
                            color: colors.primary,
                          ),
                          title: const Text('有一封信，今天可以拆了'),
                          onTap: () => _letters(),
                          trailing: IconButton(
                            tooltip: '今天收起',
                            icon: const Icon(Icons.close),
                            onPressed: () async {
                              try {
                                await widget.repository.dismissLetter(_today);
                                if (mounted) setState(() => _due = false);
                              } catch (_) {
                                if (mounted) _message('未能保存提醒偏好');
                              }
                            },
                          ),
                        ),
                      ),
                    if (_front && _anniversaries > 0)
                      SliverToBoxAdapter(
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          horizontalTitleGap: 8,
                          minLeadingWidth: 18,
                          leading: Icon(
                            Icons.history_rounded,
                            color: colors.primary,
                            size: 19,
                          ),
                          title: Text(
                            '那年今日',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$_anniversaries 条回忆',
                                style: theme.textTheme.bodySmall,
                              ),
                              Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: colors.onSurfaceVariant,
                              ),
                            ],
                          ),
                          onTap: _capturing || _pending
                              ? null
                              : () => _menu(_Menu.anniversary),
                        ),
                      ),
                    if (idea != null && _entries.isEmpty)
                      SliverToBoxAdapter(child: idea),
                    if (widget.anniversary)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                          child: Text(
                            '${_today.month} 月 ${_today.day} 日 · 往年的这一天',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                    if (root && _selected != null)
                      SliverToBoxAdapter(
                        child: ListTile(
                          title: Text(dateText(_focus)),
                          trailing: TextButton(
                            onPressed: () {
                              _selected = null;
                              _month = false;
                              _reload(reset: true);
                            },
                            child: const Text('全部日期'),
                          ),
                        ),
                      ),
                    if (_filter.active)
                      SliverToBoxAdapter(
                        child: ListTile(
                          title: Text(
                            _filter.summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _organize(),
                          trailing: IconButton(
                            tooltip: '清除筛选',
                            onPressed: () {
                              _filter = const LabelFilter();
                              _reload(reset: true);
                            },
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ),
                    if (_entries.isEmpty && !_loading && !_failed)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: widget.anniversary
                            ? const Center(child: Text('往年的今天还没有记录'))
                            : widget.collection != null && !widget.trash
                            ? Center(
                                child: Text('还没有${widget.collection!.title}'),
                              )
                            : _selected != null
                            ? Center(
                                child: Text(
                                  _filter.active ? '当天没有匹配的记录' : '这一天还没有记录',
                                ),
                              )
                            : EmptyTimeline(
                                trash: widget.trash,
                                searching:
                                    _filter.active ||
                                    _search.text.trim().isNotEmpty,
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
                        final card = TimelineCard(
                          entry: entry,
                          showDate: start && _selected == null,
                          onTap: () {
                            if (!_capturing) _detail(entry);
                          },
                        );
                        if (index == 0 && idea != null) {
                          return Column(children: [card, idea]);
                        }
                        return card;
                      },
                    ),
                    if (_entries.isNotEmpty || _loading || _failed)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 26),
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

class _Tab extends StatelessWidget {
  const _Tab(this.label, this.icon, this.selected, this.onTap);
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = selected ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          width: 64,
          height: 54,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: ink, size: 22),
              const SizedBox(height: 2),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: ink,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 12,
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
