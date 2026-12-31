import 'dart:async';

import 'package:flutter/material.dart';

import '../data/journal.dart';
import 'moods.dart';

String clockText(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

String dateText(DateTime date) => '${date.year}年${date.month}月${date.day}日';

Future<bool> confirmAction(
  BuildContext context,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class NoteEditor extends StatefulWidget {
  const NoteEditor(
    this.repository, {
    super.key,
    this.entry,
    this.draft,
    this.associate,
  });
  final Future<void> Function(String)? associate;
  final EntryRepository repository;
  final Entry? entry;
  final Note? draft;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> with WidgetsBindingObserver {
  late final _original = widget.entry?.note ?? Note.at(DateTime.now());
  late Traits traits = widget.entry?.traits ?? const Traits();
  late Note _time = widget.draft ?? _original;
  late final _title = TextEditingController(
    text: (widget.draft ?? _original).title,
  );
  late final _body = TextEditingController(
    text: (widget.draft ?? _original).body,
  );
  Timer? _debounce;
  Future<void> _writes = Future.value();
  bool _busy = false;
  String? _error;
  late bool _draftSaved = widget.draft != null;

  Note get _note =>
      Note(_title.text, _body.text, _time.occurredAt, _time.offsetMinutes);
  bool get _changed =>
      _title.text != _original.title ||
      _body.text != _original.body ||
      _time.occurredAt != _original.occurredAt ||
      _time.offsetMinutes != _original.offsetMinutes;
  Note? get _draft =>
      !_changed || (widget.entry == null && _note.isEmpty) ? null : _note;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && !_busy) _persist();
  }

  void _change() {
    setState(() {
      _draftSaved = false;
      _error = null;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), _persist);
  }

  void _persist() {
    _debounce?.cancel();
    final draft = _draft;
    // Serialize autosaves so a late draft write cannot resurrect a saved note.
    _writes = _writes.then((_) async {
      try {
        await widget.repository.writeDraft(widget.entry?.id, draft);
        if (mounted && !_busy && !(_debounce?.isActive ?? false)) {
          setState(() => _draftSaved = draft != null);
        }
      } catch (_) {
        if (mounted) setState(() => _error = '草稿未保存，请检查存储空间');
      }
    });
  }

  Future<void> _finish({bool save = false, bool discard = false}) async {
    if (_busy) return;
    _debounce?.cancel();
    setState(() => _busy = true);
    try {
      await _writes;
      if (save) {
        await widget.repository.save(
          _note,
          id: widget.entry?.id,
          traits: traits,
          associate: widget.associate,
        );
      } else {
        await widget.repository.writeDraft(
          widget.entry?.id,
          discard ? null : _draft,
        );
      }
      if (mounted) Navigator.pop(context, save);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '保存失败，内容仍在这里。请检查存储空间后重试';
        });
      }
    }
  }

  Future<void> _chooseTime() async {
    final current = _time.wallTime;
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      helpText: '发生日期',
    );
    if (!mounted || day == null) return;
    final clock = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      helpText: '发生时间',
    );
    if (!mounted || clock == null) return;
    _time = Note.at(
      DateTime(day.year, day.month, day.day, clock.hour, clock.minute),
    );
    _change();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final time = _time.wallTime;
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _finish();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回并保留草稿',
            onPressed: _busy ? null : () => _finish(),
            icon: const Icon(Icons.arrow_back),
          ),
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(widget.entry == null ? '写记录' : '编辑记录'),
          ),
          actions: [
            if (_changed || widget.draft != null)
              IconButton(
                tooltip: '放弃草稿',
                onPressed: _busy
                    ? null
                    : () async {
                        if (await confirmAction(context, '放弃这次未保存的内容？', '放弃') &&
                            mounted) {
                          await _finish(discard: true);
                        }
                      },
                icon: const Icon(Icons.delete_outline),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed:
                    _busy ||
                        (_note.isEmpty && (widget.entry?.media.isEmpty ?? true))
                    ? null
                    : () => _finish(save: true),
                child: const Text('完成'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : _chooseTime,
                    icon: const Icon(Icons.schedule, size: 17),
                    label: Text('${dateText(time)}  ${clockText(time)}'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  ),
                ),
                TextField(
                  controller: _title,
                  readOnly: _busy,
                  onChanged: (_) => _change(),
                  style: Theme.of(context).textTheme.headlineSmall,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: '标题（选填）',
                    border: InputBorder.none,
                  ),
                ),
                const Divider(height: 20),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: colors.primaryContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: traits.moods.isEmpty
                        ? const Icon(Icons.wb_sunny_outlined, size: 18)
                        : MoodIcon(traits.moods.first),
                    label: Text(
                      traits.description.isEmpty
                          ? '心情与状态（选填）'
                          : traits.description,
                    ),
                    onPressed: _busy
                        ? null
                        : () async {
                            final chosen = await pickTraits(context, traits);
                            if (mounted && chosen != null) {
                              setState(() => traits = chosen);
                            }
                          },
                  ),
                ),
                TextField(
                  autofocus: true,
                  controller: _body,
                  readOnly: _busy,
                  minLines: 5,
                  maxLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  onChanged: (_) => _change(),
                  style: const TextStyle(fontSize: 17, height: 1.7),
                  decoration: const InputDecoration(
                    hintText: '此刻，想记下什么？',
                    border: InputBorder.none,
                  ),
                ),
                if (_error != null)
                  Text(_error!, style: TextStyle(color: colors.error))
                else if (_draftSaved)
                  Text(
                    '草稿已保存到本机',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
