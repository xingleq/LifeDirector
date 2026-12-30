import 'package:flutter/material.dart';
import '../data/journal.dart';
import 'editor.dart';
import 'recorder.dart';

class OrganizePage extends StatefulWidget {
  const OrganizePage(
    this.repo,
    this.initial, {
    this.entry,
    this.private = false,
    super.key,
  });
  final bool private;
  final EntryRepository repo;
  final LabelFilter initial;
  final String? entry;
  @override
  State<OrganizePage> createState() => _OrganizeState();
}

class _OrganizeState extends State<OrganizePage> {
  late String? category = widget.initial.category?.id;
  late final tags = widget.initial.tags.map((t) => t.id).toSet();
  final catalog = <LabelKind, List<Label>>{};
  bool busy = true;
  bool get filtering => widget.entry == null;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      for (final kind in LabelKind.values) {
        catalog[kind] = await widget.repo.labels(kind, private: widget.private);
      }
    } catch (_) {
      _message('读取分类和标签失败');
    }
    if (mounted) setState(() => busy = false);
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _edit(LabelKind kind, [Label? label]) async {
    String name = label?.name ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${label == null ? "新建" : "管理"}${kind.title}'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 64,
          onChanged: (v) => name = v,
          decoration: InputDecoration(hintText: '输入${kind.title}名称'),
          onFieldSubmitted: (v) => Navigator.pop(ctx, 'save'),
        ),
        actions: [
          if (label != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: const Text('删除'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: Text(label == null ? '新建' : '重命名'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'delete' &&
        !await confirmAction(
          context,
          '从所有记录中删除「${label!.name}」？保留记录和附件。',
          '删除',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      if (result == 'delete') {
        await widget.repo.deleteLabel(kind, label!.id);
        if (kind == LabelKind.category && category == label.id) category = null;
        if (kind == LabelKind.tag) tags.remove(label.id);
      } else {
        final saved = await widget.repo.saveLabel(
          kind,
          name,
          id: label?.id,
          private: widget.private,
        );
        if (label == null) {
          if (kind == LabelKind.category) {
            category = saved.id;
          } else {
            tags.add(saved.id);
          }
        }
      }
    } catch (_) {
      _message('无法保存，请检查名称是否为空或重复');
    }
    await _load();
  }

  Future<void> _done() async {
    final selected = LabelFilter(
      category: catalog[LabelKind.category]!
          .where((c) => c.id == category)
          .firstOrNull,
      tags: catalog[LabelKind.tag]!.where((t) => tags.contains(t.id)).toList(),
    );
    setState(() => busy = true);
    try {
      if (!filtering) await widget.repo.organize(widget.entry!, selected);
      if (mounted) Navigator.pop(context, selected);
    } catch (_) {
      _message('保存失败，请重试');
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(filtering ? '筛选时间线' : '分类与标签'),
      actions: [
        TextButton(
          onPressed: busy
              ? null
              : () {
                  setState(() {
                    category = null;
                    tags.clear();
                  });
                },
          child: const Text('清空选择'),
        ),
      ],
    ),
    body: busy
        ? const Center(child: CircularProgressIndicator())
        : catalog.length != 2
        ? Center(
            child: TextButton(onPressed: _load, child: const Text('重试')),
          )
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final kind in LabelKind.values) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        kind == LabelKind.category
                            ? '分类 · 单选'
                            : filtering
                            ? '标签 · 同时满足'
                            : '标签 · 多选',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _edit(kind),
                      icon: const Icon(Icons.add),
                      label: Text('新建${kind.title}'),
                    ),
                  ],
                ),
                if (catalog[kind]!.isEmpty)
                  Text(
                    kind == LabelKind.category ? '例如 游戏、旅行、日常' : '例如 通关、周末、第一次',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final label in catalog[kind]!)
                      FilterChip(
                        selected: kind == LabelKind.category
                            ? category == label.id
                            : tags.contains(label.id),
                        label: Text(
                          label.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onSelected: (yes) => setState(() {
                          if (kind == LabelKind.category) {
                            category = yes ? label.id : null;
                          } else if (yes) {
                            tags.add(label.id);
                          } else {
                            tags.remove(label.id);
                          }
                        }),
                        deleteIcon: const Icon(Icons.more_vert, size: 18),
                        deleteButtonTooltipMessage: '管理${label.name}',
                        onDeleted: () => _edit(kind, label),
                      ),
                  ],
                ),
                const SizedBox(height: 28),
              ],
              Text(
                '点名称选择，点旁边的 ⋮ 管理。新建、重命名和删除会立即应用到全库。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.all(16),
      child: FilledButton(
        onPressed: busy || catalog.length != 2 ? null : _done,
        child: Text(filtering ? '应用筛选' : '保存分类与标签'),
      ),
    ),
  );
}

class AttachmentsPage extends StatefulWidget {
  const AttachmentsPage(this.repo, this.entry, {super.key});
  final EntryRepository repo;
  final Entry entry;
  @override
  State<AttachmentsPage> createState() => _AttachmentsState();
}

class _AttachmentsState extends State<AttachmentsPage> {
  List<MediaItem>? items;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run([Future<void> Function()? operation]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await operation?.call();
      items = await widget.repo.attachments(widget.entry.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is StateError ? e.message : '操作失败，请重试')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _remove(MediaItem m, int count) async {
    if (count == 1 && widget.entry.note.isEmpty) {
      if (await confirmAction(context, '这是记录的最后一份内容。要将整条记录移入回收站吗？', '移入回收站') &&
          mounted) {
        await _run(() async {
          await widget.repo.setTrashed(widget.entry.id, true);
          if (mounted) Navigator.pop(context);
        });
      }
    } else {
      await _run(() => widget.repo.setRemoved(widget.entry.id, m.id, true));
    }
  }

  Future<void> _purge(MediaItem m) async {
    if (await confirmAction(
          context,
          '永久删除这份附件的应用内副本？此操作无法撤销，不影响系统相册、已摘入胶囊的副本和已有备份。',
          '永久删除',
        ) &&
        mounted) {
      await _run(() => widget.repo.purgeAttachment(widget.entry.id, m.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = items;
    final count = list?.where((m) => !m.removed).length ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('管理附件')),
      body: SafeArea(
        child: list == null
            ? Center(
                child: busy
                    ? const CircularProgressIndicator()
                    : TextButton(
                        onPressed: () => _run(),
                        child: const Text('重试'),
                      ),
              )
            : list.isEmpty
            ? const Center(child: Text('没有附件'))
            : AbsorbPointer(
                absorbing: busy,
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (ctx, i) {
                    final m = list[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (i == count || i == 0)
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: Text(
                              m.removed ? '已移除 · 仍可恢复' : '展示顺序 · $count 份',
                              style: Theme.of(ctx).textTheme.titleMedium,
                            ),
                          ),
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          leading: SizedBox.square(
                            dimension: 40,
                            child: m.photo
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.file(
                                      m.file,
                                      fit: BoxFit.cover,
                                      cacheWidth: 128,
                                      errorBuilder: (_, _, _) =>
                                          const Icon(Icons.broken_image),
                                    ),
                                  )
                                : Icon(
                                    m.video
                                        ? Icons.videocam_outlined
                                        : Icons.mic_none,
                                  ),
                          ),
                          title: Text(
                            '${m.video
                                ? "视频"
                                : m.audio
                                ? "录音"
                                : "照片"} ${i + 1}',
                          ),
                          subtitle: m.photo
                              ? null
                              : Text(
                                  durationText(
                                    Duration(milliseconds: m.durationMs ?? 0),
                                  ),
                                ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: m.removed
                                ? [
                                    IconButton(
                                      tooltip: '恢复附件',
                                      onPressed: () => _run(
                                        () => widget.repo.setRemoved(
                                          widget.entry.id,
                                          m.id,
                                          false,
                                        ),
                                      ),
                                      icon: const Icon(Icons.restore),
                                    ),
                                    IconButton(
                                      tooltip: '永久删除附件',
                                      onPressed: () => _purge(m),
                                      icon: Icon(
                                        Icons.delete_forever_outlined,
                                        color: Theme.of(ctx).colorScheme.error,
                                      ),
                                    ),
                                  ]
                                : [
                                    for (final step in [-1, 1])
                                      IconButton(
                                        tooltip: step < 0 ? '上移' : '下移',
                                        onPressed:
                                            i + step < 0 || i + step >= count
                                            ? null
                                            : () => _run(
                                                () =>
                                                    widget.repo.moveAttachment(
                                                      widget.entry.id,
                                                      m.id,
                                                      step,
                                                    ),
                                              ),
                                        icon: Icon(
                                          step < 0
                                              ? Icons.arrow_upward
                                              : Icons.arrow_downward,
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: '移除附件',
                                      onPressed: () => _remove(m, count),
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                    ),
                                  ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
      ),
    );
  }
}
