import 'package:flutter/material.dart';
import '../data/journal.dart';
import 'editor.dart';
import 'backup_page.dart';
import 'media_widgets.dart';

class StoragePage extends StatefulWidget {
  const StoragePage(this.repo, {super.key});
  final EntryRepository repo;
  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  late Future<StorageReport> report = widget.repo.storageReport();
  void refresh() => setState(() => report = widget.repo.storageReport());
  Future<void> open(StorageGroup group, {String? kind}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => _Files(widget.repo, group, kind)),
    );
    if (mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('存储空间'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder(
          future: report,
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return Center(
                child: TextButton(
                  onPressed: refresh,
                  child: const Text('无法读取空间，点击重试'),
                ),
              );
            }
            final s = snap.requireData;
            const live = StorageGroup.active,
                removed = StorageGroup.removed,
                trash = StorageGroup.trash;
            final active = s.groups[live]!;
            final kinds = [
              ('photo', '照片', Icons.photo_outlined, c.primary),
              ('video', '视频', Icons.movie_outlined, c.tertiary),
              ('audio', '录音', Icons.mic_none, c.secondary),
            ];
            Widget row(
              String label,
              IconData icon,
              int bytes,
              String sub,
              VoidCallback? action,
            ) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon, color: c.primary),
              title: Text(label),
              subtitle: Text(sub),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(sizeText(bytes)),
                  if (action != null) const Icon(Icons.chevron_right, size: 19),
                ],
              ),
              onTap: action,
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 30),
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: c.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('当前资料库 · 全部原件', style: type.bodyMedium),
                      Text(
                        sizeText(s.originals),
                        style: type.headlineLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: c.primary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          height: 12,
                          child: Row(
                            children: [
                              for (final k in kinds)
                                if (active.containsKey(k.$1))
                                  Expanded(
                                    flex: active[k.$1]!.bytes,
                                    child: ColoredBox(
                                      color: k.$4,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                              if (s.capsuleBytes > 0)
                                Expanded(
                                  flex: s.capsuleBytes,
                                  child: ColoredBox(
                                    color: c.tertiary,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              if (s.reclaimable > 0 || s.originals == 0)
                                Expanded(
                                  flex: s.reclaimable + 1,
                                  child: ColoredBox(
                                    color: c.outlineVariant,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 5,
                        children: [
                          for (final k in [
                            ...kinds,
                            if (s.capsuleBytes > 0)
                              (
                                'capsules',
                                '胶囊',
                                Icons.mail_outline,
                                c.tertiary,
                              ),
                            (
                              'bin',
                              '可清理',
                              Icons.delete_outline,
                              c.outlineVariant,
                            ),
                          ])
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.circle, size: 9, color: k.$4),
                                const SizedBox(width: 4),
                                Text(k.$2, style: type.bodySmall),
                              ],
                            ),
                        ],
                      ),
                      if (s.freeBytes != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Text(
                            '设备可用空间  ${sizeText(s.freeBytes!)}',
                            style: type.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(child: Text('在用附件', style: type.titleMedium)),
                    TextButton(
                      onPressed: () => open(live),
                      child: const Text('查看大文件'),
                    ),
                  ],
                ),
                for (final k in kinds)
                  row(
                    k.$2,
                    k.$3,
                    active[k.$1]?.bytes ?? 0,
                    '${active[k.$1]?.count ?? 0} 份',
                    active.containsKey(k.$1)
                        ? () => open(live, kind: k.$1)
                        : null,
                  ),
                const Divider(height: 28),
                Text(
                  '可清理  ${sizeText(s.reclaimable)}',
                  style: type.titleMedium,
                ),
                row(
                  '已移除附件',
                  Icons.remove_circle_outline,
                  s.bytes(removed),
                  '${s.count(removed)} 份，可恢复',
                  s.count(removed) > 0 ? () => open(removed) : null,
                ),
                row(
                  '回收站',
                  Icons.delete_outline,
                  s.bytes(trash),
                  '${s.trashedEntries} 条，含全部附件',
                  s.trashedEntries > 0 ? () => open(trash) : null,
                ),
                Text(
                  '可清理大小按原件字节数计算。清理前建议先备份。清理手记不影响已摘入胶囊的独立副本。',
                  style: type.bodySmall,
                ),
                const Divider(height: 28),
                if (s.capsuleBytes > 0)
                  row(
                    '时光胶囊',
                    Icons.mail_outline,
                    s.capsuleBytes,
                    '含草稿和胶囊回收站',
                    null,
                  ),
                Text('其他数据', style: type.titleMedium),
                row(
                  '当前数据库',
                  Icons.storage_outlined,
                  s.databaseBytes,
                  '包含草稿与索引',
                  null,
                ),
                if (s.previousBytes != null)
                  row(
                    '上一个资料库',
                    Icons.history,
                    s.previousBytes!,
                    '在「数据与备份」中管理',
                    null,
                  ),
                Text('以上不含应用程序、系统缓存、系统相册和已导出的加密备份。', style: type.bodySmall),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Files extends StatefulWidget {
  const _Files(this.repo, this.group, this.kind);
  final EntryRepository repo;
  final StorageGroup group;
  final String? kind;
  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> {
  final items = <StoredItem>[];
  final selected = <String>{};
  bool loading = false, failed = false, more = false;
  bool get trash => widget.group == StorageGroup.trash;
  bool get active => widget.group == StorageGroup.active;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final rows = await widget.repo.storedItems(
        widget.group,
        kind: widget.kind,
        offset: append ? items.length : 0,
        limit: 41,
      );
      if (!append) {
        items.clear();
        selected.clear();
      }
      items.addAll(rows.take(40));
      more = rows.length > 40;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => loading = false);
  }

  String title(StoredItem i) => i.note.title.isNotEmpty
      ? i.note.title
      : i.note.body.isNotEmpty
      ? i.note.body
      : '${dateText(i.note.wallTime)}的记录';
  Future<void> _preview(StoredItem item) async {
    final media = trash
        ? await widget.repo.attachments(item.entryId)
        : [item.media!];
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
          child: MediaContent(
            media,
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title(item),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (item.note.title.isNotEmpty && item.note.body.isNotEmpty)
                  Text(item.note.body),
                const SizedBox(height: 8),
                Text(
                  '${dateText(item.note.wallTime)} · ${sizeText(item.bytes)}',
                ),
                if (trash && media.any((m) => m.removed))
                  const Text('这里也展示了已移除的附件。'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _change(Future<void> Function() op) async {
    if (loading) return;
    setState(() => loading = true);
    String? error;
    try {
      await op();
    } catch (e) {
      error = e is StateError ? e.message : '操作未完全成功，请刷新核对，文件清理会在下次启动重试。';
    }
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
    loading = false;
    await _load();
  }

  Future<void> _remove(StoredItem item) async {
    if (!active) {
      return _change(
        () => trash
            ? widget.repo.setTrashed(item.entryId, false)
            : widget.repo.setRemoved(item.entryId, item.id, false),
      );
    }
    final entry = await widget.repo.getEntry(item.entryId);
    if (!mounted || entry == null) return;
    final last = entry.note.isEmpty && entry.media.length == 1;
    if (await confirmAction(
          context,
          last ? '这是唯一内容。将整条记录移入回收站？' : '将此附件移至「已移除附件」？仍可恢复，永久清理后才会释放空间。',
          last ? '移入回收站' : '移除',
        ) &&
        mounted) {
      await _change(
        () => last
            ? widget.repo.setTrashed(item.entryId, true)
            : widget.repo.setRemoved(item.entryId, item.id, true),
      );
    }
  }

  Future<void> _clear(List<StoredItem> chosen, int bytes) async {
    final name = trash ? '条记录（含草稿与所有附件）' : '份已移除附件';
    if (await confirmAction(
          context,
          '永久删除选中的 ${chosen.length} $name？原件共 ${sizeText(bytes)}。无法撤销，不影响系统相册和已有备份。',
          '确认永久删除',
        ) &&
        mounted) {
      await _change(() => widget.repo.purgeSelection(chosen));
    }
  }

  @override
  Widget build(BuildContext context) {
    final chosen = items.where((i) => selected.contains(i.id)).toList();
    final bytes = chosen.fold<int>(0, (n, i) => n + i.bytes);
    return PopScope(
      canPop: !loading,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            trash
                ? '回收站'
                : active
                ? ({'photo': '照片', 'video': '视频', 'audio': '录音'}[widget.kind] ??
                      '大文件')
                : '已移除附件',
          ),
          actions: [
            if (!active && items.isNotEmpty)
              TextButton(
                onPressed: loading
                    ? null
                    : () => setState(() {
                        if (selected.length == items.length) {
                          selected.clear();
                        } else {
                          selected.addAll(items.map((i) => i.id));
                        }
                      }),
                child: Text(selected.length == items.length ? '取消全选' : '全选已加载'),
              ),
          ],
        ),
        bottomNavigationBar: chosen.isEmpty
            ? null
            : SafeArea(
                minimum: const EdgeInsets.all(14),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
                  onPressed: loading ? null : () => _clear(chosen, bytes),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: Text('永久清理 ${chosen.length} 项 · ${sizeText(bytes)}'),
                ),
              ),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: loading,
            child: ListView.builder(
              itemCount: items.length + 2,
              itemBuilder: (ctx, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Text(
                      '按大小降序排列，点按预览',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  );
                }
                if (index > items.length) {
                  return Center(
                    child: loading
                        ? const CircularProgressIndicator()
                        : failed
                        ? TextButton(
                            onPressed: () => _load(),
                            child: const Text('读取失败，重试'),
                          )
                        : more
                        ? TextButton(
                            onPressed: () => _load(append: true),
                            child: const Text('加载更多'),
                          )
                        : items.isEmpty
                        ? const Text('暂无内容')
                        : const SizedBox.shrink(),
                  );
                }
                final i = items[index - 1], m = i.media;
                final kind = trash
                    ? '${i.count} 份附件'
                    : m!.audio
                    ? '录音'
                    : m.video
                    ? '视频'
                    : '照片';
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  horizontalTitleGap: 10,
                  leading: !active
                      ? Checkbox(
                          value: selected.contains(i.id),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              selected.add(i.id);
                            } else {
                              selected.remove(i.id);
                            }
                          }),
                        )
                      : SizedBox.square(
                          dimension: 46,
                          child: m!.audio
                              ? const Icon(Icons.mic_none)
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Cover(m, width: 150),
                                ),
                        ),
                  title: Text(
                    title(i),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '$kind · ${sizeText(i.bytes)}\n${dateText(i.note.wallTime)}',
                  ),
                  isThreeLine: true,
                  trailing: TextButton(
                    onPressed: () => _remove(i),
                    child: Text(active ? '移除' : '恢复'),
                  ),
                  onTap: () => _preview(i),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
