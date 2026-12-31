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
  bool _checking = false, _cancel = false;
  Future<List<LocalLibrary>>? _others;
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
    } on InsufficientSpace catch (e) {
      _result =
          '本机需要预留 ${sizeText(e.requiredBytes)}，当前仅剩 ${sizeText(e.free)}。请清理空间后重试。';
    } on CheckCancelled {
      _result = '已停止检查，未修改任何资料。';
    } catch (_) {
      _result = error;
    } finally {
      if (mounted) {
        setState(() {
          _progress = null;
          _checking = false;
          _status = widget.repo.backupStatus();
          _others = null;
        });
      }
    }
  }

  Future<void> _check() => _run(() async {
    _checking = true;
    _cancel = false;
    _update('正在检查数据库和原件…');
    final report = await widget.repo.checkLibrary(
      cancelled: () => _cancel || !mounted,
      progress: (i, n) => _update('正在核对原件内容  $i / $n'),
    );
    if (report.damaged + report.missing == 0) {
      return '检查通过。数据库与 ${report.total} 份原件均正常，包含时光胶囊、已移除和回收站内的附件。';
    }
    return '共检查 ${report.total} 份原件，缺失 ${report.missing} 份，内容异常或无法读取 ${report.damaged} 份。请保留已有备份，暂缓清理。';
  }, '资料检查未通过，请保留手机数据和之前的备份。');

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
            (info) =>
                mounted ? _confirmBackup(context, info) : Future.value(false),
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

  Future<void> _other(LocalLibrary library) async {
    if (!await confirmAction(context, '切换到这份资料库？当前资料库会保留，内容不会合并。', '切换') ||
        !mounted) {
      return;
    }
    await _run(() async {
      await widget.repo.openOtherLibrary(library.name);
      return '已切换，请返回时间线核对。';
    }, '无法切换，请检查资料库和可用空间。');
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
                Card(
                  color: theme.colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 7),
                            const Text('本机原件'),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          sizeText(status.bytes),
                          style: theme.textTheme.headlineLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  last == null
                      ? '还没有在此库验证过导出'
                      : '上次验证  ${dateText(last)} ${clockText(last)}',
                ),
                const SizedBox(height: 6),
                Text(
                  '待备份 · 记录 ${changes["entry.upsert"] ?? 0}  · 永久删除 ${changes["entry.purge"] ?? 0}  · 分类、标签、故事与胶囊 $labels',
                  style: theme.textTheme.bodySmall,
                ),
                if (status.draftsChanged) const Text('草稿有变化，请重新导出完整备份。'),
                const SizedBox(height: 24),
                if (_progress != null) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(_progress!),
                  const Text('请保持应用在前台，大视频需要更长时间。'),
                  if (_checking)
                    TextButton(
                      onPressed: () => _cancel = true,
                      child: const Text('停止检查'),
                    ),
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
                  TextButton.icon(
                    icon: const Icon(Icons.fact_check_outlined),
                    onPressed: _check,
                    label: const Text('检查数据库与原件'),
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
                  ] else
                    FutureBuilder(
                      future: _others ??= widget.repo.otherLibraries(),
                      builder: (_, result) =>
                          _LibraryList(result.data ?? [], onSelect: _other),
                    ),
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

Future<bool> _confirmBackup(
  BuildContext context,
  BackupInfo info, {
  bool rescue = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认切换到这份备份？'),
        content: SingleChildScrollView(
          child: Text(
            '备份时间  ${dateText(info.created)} ${clockText(info.created)}\n\n${info.count} 条记录（含回收站）\n${info.files} 份附件 · ${sizeText(info.size)}\n'
            '${info.start == null ? "" : "${dateText(info.start!)} 至 ${dateText(info.end!)}\n"}'
            '${rescue ? "校验已通过。将单独打开这份备份，保留原来的目录。" : "校验已通过。旧库会留在本机，可以切回。"}',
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

class _LibraryList extends StatelessWidget {
  const _LibraryList(this.items, {required this.onSelect});
  final List<LocalLibrary> items;
  final ValueChanged<LocalLibrary> onSelect;
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text('可打开的其他资料库', style: Theme.of(context).textTheme.titleMedium),
        for (final item in items)
          Card(
            child: ListTile(
              title: Text('${item.count} 条记录 · ${item.drafts} 份草稿'),
              subtitle: Text(
                '${item.latest == null ? "暂无记录" : "最近一条  ${dateText(item.latest!)}"}\n${item.name == "main" ? "初始资料库" : "恢复库 · ${item.name.substring(8, 16)}"}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onSelect(item),
            ),
          ),
      ],
    );
  }
}

class LibraryRecovery extends StatefulWidget {
  const LibraryRecovery({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  State<LibraryRecovery> createState() => _LibraryRecoveryState();
}

class _LibraryRecoveryState extends State<LibraryRecovery> {
  late final _candidates = libraryRoot().then((root) => localLibraries(root));
  String? _progress, _message;
  Future<void> _run(LocalLibrary? library) async {
    if (_progress != null) return;
    setState(() {
      _progress = '正在核对资料…';
      _message = null;
    });
    try {
      final root = await libraryRoot();
      if (!mounted) return;
      if (library != null) {
        if (!await confirmAction(
          context,
          '打开这份含 ${library.count} 条记录、${library.drafts} 份草稿的资料库？其他目录将保留。',
          '确认打开',
        )) {
          return;
        }
        await recoverLocalLibrary(root, library.name);
      } else {
        final password = await showDialog<String>(
          context: context,
          builder: (_) => const _Password(true),
        );
        if (password == null || !mounted) return;
        final changed = await recoverBackup(
          root,
          password,
          (info) => mounted
              ? _confirmBackup(context, info, rescue: true)
              : Future.value(false),
          progress: (text) {
            if (mounted) setState(() => _progress = text);
          },
        );
        if (!changed) return;
      }
      if (mounted) widget.onRetry();
    } catch (_) {
      _message = '未能打开。请检查可用空间、备份文件和密码，原目录已保留。';
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('找回本地手记')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('暂时无法打开资料库', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const Text('请勿卸载或清除应用数据。检查手机剩余空间后重试，或核对下方资料库。也可以单独恢复一份加密备份，原目录会保留。'),
          const SizedBox(height: 20),
          if (_message != null)
            Text(
              _message!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_progress != null) ...[
            const LinearProgressIndicator(),
            Text(_progress!),
          ] else ...[
            FilledButton(onPressed: widget.onRetry, child: const Text('重新打开')),
            OutlinedButton.icon(
              onPressed: () => _run(null),
              icon: const Icon(Icons.restore),
              label: const Text('从备份恢复'),
            ),
          ],
          FutureBuilder(
            future: _candidates,
            builder: (_, result) {
              if (_progress != null) return const SizedBox.shrink();
              if (result.hasError) return const Text('无法读取本机目录，请检查存储空间。');
              if (!result.hasData) return const Text('正在检查本机资料库…');
              if (result.requireData.isEmpty) {
                return const Text('未找到通过检查的本地资料库。');
              }
              return _LibraryList(result.requireData, onSelect: _run);
            },
          ),
        ],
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
