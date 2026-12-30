import 'package:flutter/material.dart';
import '../data/journal.dart';
import 'editor.dart';

String sizeText(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1073741824) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  return '${(bytes / 1073741824).toStringAsFixed(2)} GB';
}

class BackupPage extends StatefulWidget {
  const BackupPage(this.repo, {super.key});
  final EntryRepository repo;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late Future<BackupStatus> _status = widget.repo.backupStatus();
  String? _progress;
  String? _result;
  void _update(String text) {
    if (mounted) setState(() => _progress = text);
  }

  Future<void> _run(Future<String> Function() action, String error) async {
    if (_progress != null) return;
    setState(() {
      _progress = '准备中…';
      _result = null;
    });
    try {
      _result = await action();
    } catch (_) {
      _result = error;
    } finally {
      if (mounted) {
        setState(() {
          _progress = null;
          _status = widget.repo.backupStatus();
        });
      }
    }
  }

  Future<void> _backup(bool restore) async {
    if (restore &&
        !await confirmAction(
          context,
          '恢复会整体切换资料库，不会合并。建议先导出当前数据。验证通过后还需确认。',
          '选择备份',
        )) {
      return;
    }
    if (!mounted) return;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _Password(restore),
    );
    if (!mounted || password == null) return;
    await _run(
      () async {
        _update('请选择本地文件位置…');
        if (restore) {
          final changed = await widget.repo.restoreBackup(
            password,
            _confirm,
            progress: _update,
          );
          return changed ? '已恢复。请返回时间线核对内容，确认无误后再清理旧库。' : '已取消，当前资料库未改变。';
        }
        final info = await widget.repo.exportBackup(
          password,
          progress: _update,
        );
        return info == null
            ? '已取消导出。'
            : '已导出并回读验证 ${info.count} 条记录、${info.files} 份附件。请将加密文件复制到 Windows。';
      },
      restore
          ? '恢复失败，当前资料库未切换。请检查密码、备份完整性、版本及可用空间。'
          : '导出或回读失败。请检查文件权限、原件与空间。不要使用这次生成的文件。',
    );
  }

  Future<bool> _confirm(BackupInfo info) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('确认切换到这份备份？'),
            content: SingleChildScrollView(
              child: Text(
                '备份时间  ${dateText(info.created)} ${clockText(info.created)}\n\n${info.count} 条记录（含回收站）\n${info.files} 份附件 · ${sizeText(info.size)}\n${info.start == null ? "" : "${dateText(info.start!)} 至 ${dateText(info.end!)}\n"}\n校验已通过。旧库会留在本机，可以切回。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确认恢复'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _previous(bool remove) async {
    if (!await confirmAction(
          context,
          remove
              ? '永久删除上一个资料库的全部记录和附件？请先确认当前资料完整。'
              : '切回上一个资料库？当前资料库会保留，两边的更改不会合并。',
          remove ? '永久删除旧库' : '切回旧库',
        ) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await widget.repo.previousLibrary(remove: remove);
      return remove ? '旧库已移除。' : '已切回上一个资料库。';
    }, '操作未完成，请检查存储空间后重试。');
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _progress == null,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('数据与备份'),
        automaticallyImplyLeading: _progress == null,
      ),
      body: SafeArea(
        child: FutureBuilder(
          future: _status,
          builder: (ctx, snapshot) {
            final status = snapshot.data;
            if (status == null) {
              return Center(
                child: snapshot.hasError
                    ? TextButton(
                        onPressed: () => setState(
                          () => _status = widget.repo.backupStatus(),
                        ),
                        child: const Text('读取失败，重试'),
                      )
                    : const CircularProgressIndicator(),
              );
            }
            final last = status.last;
            final changes = status.changes;
            final labels = changes.entries
                .where((e) => !e.key.startsWith('entry.'))
                .fold<int>(0, (n, e) => n + e.value);
            final theme = Theme.of(context);
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  '本机原件  ${sizeText(status.bytes)}',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                Text(
                  last == null
                      ? '还没有在此库验证过导出'
                      : '上次验证  ${dateText(last)} ${clockText(last)}',
                ),
                const SizedBox(height: 6),
                Text(
                  '待备份 · 记录 ${changes["entry.upsert"] ?? 0}  · 永久删除 ${changes["entry.purge"] ?? 0}  · 分类与标签 $labels',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                if (_progress != null) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(_progress!),
                  const Text('请保持应用在前台，大视频需要更长时间。'),
                ] else ...[
                  if (_result != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_result!),
                      ),
                    ),
                  FilledButton.icon(
                    icon: const Icon(Icons.lock_outline),
                    onPressed: () => _backup(false),
                    label: const Text('导出完整加密备份'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.restore),
                    onPressed: status.hasPrevious ? null : () => _backup(true),
                    label: const Text('从备份恢复'),
                  ),
                  if (status.hasPrevious) ...[
                    const Divider(height: 32),
                    Text('已保留上一个资料库', style: theme.textTheme.titleMedium),
                    const Text('核对时间线后再清理。再次导入前，需要清理旧库。'),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => _previous(false),
                          child: const Text('切回上一个库'),
                        ),
                        TextButton(
                          onPressed: () => _previous(true),
                          child: Text(
                            '清理旧库',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
                const Divider(height: 36),
                Text('备份到 Windows', style: theme.textTheme.titleMedium),
                const SizedBox(height: 10),
                const Text(
                  '1. 选择手机本地目录或 U 盘，保留上一份已验证的文件。\n\n2. 回读成功后，将 .tar.age 文件复制到电脑。正文、草稿、标签、回收站和全部可恢复原件都在加密包中。\n\n3. 换机时将文件复制到新手机，输入原密码后核对并恢复。\n\n密码无法找回。手机资料库仍在应用私有目录，卸载会删除数据。',
                  style: TextStyle(height: 1.55),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Password extends StatefulWidget {
  const _Password(this.restore);
  final bool restore;
  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> {
  final first = TextEditingController();
  final second = TextEditingController();
  bool show = false;
  String? error;
  @override
  void dispose() {
    first.dispose();
    second.dispose();
    super.dispose();
  }

  void _submit() {
    if (first.text.trim().isEmpty) {
      setState(() => error = '请输入密码');
      return;
    }
    if (!widget.restore) {
      if (first.text.trim().runes.length < 10) {
        setState(() => error = '请使用至少 10 个字符的密码');
        return;
      }
      if (first.text != second.text) {
        setState(() => error = '两次输入的密码不一致');
        return;
      }
    }
    Navigator.pop(context, first.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.restore ? '输入备份密码' : '设置备份密码'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.restore) const Text('至少 10 个字符。请单独保管，遗失后无法找回。'),
          for (final c in [first, if (!widget.restore) second])
            TextField(
              controller: c,
              autofocus: c == first,
              obscureText: !show,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: c == first ? '密码' : '再次输入密码',
              ),
            ),
          CheckboxListTile(
            value: show,
            onChanged: (v) => setState(() => show = v!),
            title: const Text('显示密码'),
            contentPadding: EdgeInsets.zero,
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.restore ? '选择文件' : '选择保存位置'),
      ),
    ],
  );
}
