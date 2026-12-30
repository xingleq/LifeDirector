import 'dart:io';
import 'package:flutter/material.dart';
import '../data/journal.dart';
import 'backup_page.dart';
import 'editor.dart';

class AlbumPage extends StatefulWidget {
  const AlbumPage(this.repo, this.plan, {super.key});
  final EntryRepository repo;
  final AlbumPlan plan;
  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  AlbumPlan get plan => widget.plan;
  Future<void> date(List<AlbumPhoto> photos) async {
    final d = await showDatePicker(
      context: context,
      initialDate: photos.first.day ?? DateTime.now(),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      helpText: '选择手记日期',
    );
    if (mounted && d != null) {
      setState(() {
        for (final p in photos) {
          p.date = d;
        }
      });
    }
  }

  Future<void> target(DateTime d) async {
    try {
      final entries = await widget.repo.list(day: d, limit: -1);
      if (!mounted) return;
      final key = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Text('新建一条手记'),
                leading: const Icon(Icons.add),
                onTap: () => Navigator.pop(c, ''),
              ),
              if (entries.isEmpty) const ListTile(title: Text('当天还没有其他手记')),
              for (final e in entries)
                ListTile(
                  leading: Text(clockText(e.note.wallTime)),
                  title: Text(
                    e.note.title.isEmpty
                        ? (e.note.body.isEmpty ? '已有素材' : e.note.body)
                        : e.note.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(c, e.id),
                ),
            ],
          ),
        ),
      );
      if (mounted && key != null) {
        setState(() {
          if (key.isEmpty) {
            plan.targets.remove(d);
          } else {
            plan.targets[d] = key;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法读取当天手记')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = <DateTime?, List<AlbumPhoto>>{};
    for (final p in plan.photos) {
      (days[p.day] ??= []).add(p);
    }
    final groups = plan.groups;
    final missing = plan.selected.where((p) => p.day == null).toList();
    final dup = plan.photos.where((p) => p.duplicate).length;
    final dates = days.keys.toList()
      ..sort(
        (a, b) => a == b
            ? 0
            : a == null
            ? -1
            : b == null
            ? 1
            : b.compareTo(a),
      );
    return Scaffold(
      appBar: AppBar(title: const Text('整理过去的回忆')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: missing.isNotEmpty || groups.isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: Text(
              missing.isEmpty
                  ? '确认导入 ${plan.selected.length} 张 · ${sizeText(plan.bytes)}'
                  : '还有 ${missing.length} 张待确认日期',
            ),
          ),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: 1 + dates.length,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Text(
              '按天整理 · 新建 ${groups.keys.where((d) => !plan.targets.containsKey(d)).length} 条，追加 ${groups.keys.where(plan.targets.containsKey).length} 条\n'
              '${plan.unreadable == 0 ? "" : "有 ${plan.unreadable} 张无法读取，已跳过。"}'
              '${dup == 0 ? "" : "发现 $dup 张重复照片，默认跳过。"}点小图可单独改日期。原相册保持不变。',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(height: 1.7),
            );
          }
          final d = dates[i - 1], items = days[d]!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Checkbox(
                    value: items.every((p) => p.selected),
                    onChanged: (value) => setState(() {
                      for (final p in items) {
                        p.selected = value!;
                      }
                    }),
                  ),
                  TextButton(
                    onPressed: () => date(items),
                    child: Text(d == null ? '选择日期' : dateText(d)),
                  ),
                  if (d != null)
                    TextButton(
                      onPressed: () => target(d),
                      child: Text(
                        plan.targets.containsKey(d) ? '追加到已有手记 ▾' : '新建手记 ▾',
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in items)
                    SizedBox.square(
                      dimension: 94,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          InkWell(
                            onTap: () => date([p]),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(
                                File(p.source),
                                cacheWidth: 220,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.broken_image),
                              ),
                            ),
                          ),
                          if (p.duplicate)
                            const Align(
                              alignment: Alignment.bottomLeft,
                              child: ColoredBox(
                                color: Colors.black54,
                                child: Text(
                                  ' 重复 ',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                          Align(
                            alignment: Alignment.topRight,
                            child: Checkbox(
                              fillColor: WidgetStateProperty.resolveWith(
                                (s) => s.contains(WidgetState.selected)
                                    ? null
                                    : Colors.white70,
                              ),
                              value: p.selected,
                              onChanged: (v) => setState(() => p.selected = v!),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          );
        },
      ),
    );
  }
}
