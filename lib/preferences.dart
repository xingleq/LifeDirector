import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'style.dart';
import 'opening.dart';

class JournalPreferences extends ChangeNotifier {
  JournalPreferences({MethodChannel? channel})
    : _channel =
          channel ??
          (Platform.isAndroid
              ? const MethodChannel('app.lifedirector.journal/settings')
              : null) {
    ready = _channel == null;
  }
  final MethodChannel? _channel;
  late bool ready;
  bool failed = false,
      locked = false,
      lock = false,
      shield = false,
      ideas = true,
      busy = false;
  int theme = 0, days = 7;
  bool welcomed = true, privatePage = false;
  Future<bool> verify() async {
    if (_channel == null || busy || locked) return false;
    try {
      return await _channel.invokeMethod<bool>('unlock') == true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> protectPrivate(bool active) async {
    if (await _channel?.invokeMethod<bool>('privatePage', active) != true) {
      throw StateError('无法保护屏幕');
    }
    privatePage = active;
  }

  String? error;
  bool night(DateTime now) => theme == 0 ? isNight(now) : theme == 2;

  Future<void> load() async {
    if (ready) return;
    try {
      final data = await _channel!.invokeMapMethod<String, dynamic>('read');
      if (data == null) throw StateError('无法读取设置');
      lock = data['lock'] ?? false;
      locked = lock;
      shield = data['shield'] ?? false;
      ideas = data['ideas'] ?? true;
      welcomed = data['welcomed'] ?? false;
      theme = data['theme'] ?? 0;
      days = data['days'] ?? 7;
      ready = true;
      failed = false;
    } catch (_) {
      failed = true;
    }
    notifyListeners();
  }

  void background() {
    if ((lock || privatePage) && !locked) {
      locked = true;
      error = null;
      FocusManager.instance.primaryFocus?.unfocus();
      notifyListeners();
    }
  }

  Future<void> change(String key, [Object? value]) async {
    if (!ready || busy || (locked && key != 'unlock')) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (_channel != null &&
          await _channel.invokeMethod<bool>(key, value) != true) {
        error = '操作未完成，请重试';
        return;
      }
      switch (key) {
        case 'welcomed':
          welcomed = true;
        case 'unlock':
          locked = false;
        case 'lock':
          lock = value as bool;
          locked = false;
        case 'shield':
          shield = value as bool;
        case 'ideas':
          ideas = value as bool;
        case 'theme':
          theme = value as int;
        case 'days':
          days = value as int;
      }
    } on PlatformException catch (e) {
      error = e.code == 'setup' ? '请先在手机设置中启用安全锁屏' : '无法完成验证或保存，请重试';
    } catch (_) {
      error = '设置未能保存，请重试';
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}

class PreferencesScope extends InheritedNotifier<JournalPreferences> {
  const PreferencesScope({
    super.key,
    required super.notifier,
    required super.child,
  });
  static JournalPreferences? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PreferencesScope>()?.notifier;
}

class JournalGate extends StatefulWidget {
  const JournalGate({super.key, required this.child});
  final Widget child;
  @override
  State<JournalGate> createState() => _JournalGateState();
}

class _JournalGateState extends State<JournalGate> {
  bool opened = false;
  @override
  Widget build(BuildContext context) {
    final settings = PreferencesScope.of(context)!;
    final blocked = !settings.ready || settings.locked;
    if (!settings.ready && !settings.failed && !opened) {
      return const ColoredBox(color: Color(0xff0d0b2b));
    }
    if (!blocked) opened = true;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (opened)
          Offstage(
            offstage: blocked,
            child: ExcludeFocus(excluding: blocked, child: widget.child),
          ),
        if (blocked)
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const LifeMark(),
                      const SizedBox(height: 18),
                      Text(
                        'Life Director 手记',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 22),
                      if (settings.failed) ...[
                        const Text('无法读取隐私设置，手记已暂时隐藏。'),
                        TextButton(
                          onPressed: settings.load,
                          child: const Text('重试'),
                        ),
                      ] else if (settings.ready) ...[
                        FilledButton.icon(
                          onPressed: settings.busy
                              ? null
                              : () => settings.change('unlock'),
                          icon: const Icon(Icons.lock_open_rounded),
                          label: const Text('解锁手记'),
                        ),
                        if (settings.error != null)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(settings.error!),
                          ),
                      ] else
                        const CircularProgressIndicator(),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final prefs = PreferencesScope.of(context)!;
    final theme = Theme.of(context);
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 6),
      child: Text(
        title,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    Widget toggle(String title, String subtitle, String key, bool value) =>
        SwitchListTile(
          title: Text(title),
          subtitle: Text(subtitle),
          value: value,
          onChanged: prefs.busy ? null : (v) => prefs.change(key, v),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('偏好与隐私')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 32),
          children: [
            section('手记外观'),
            Card(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final (i, label) in ['自动', '杏子橙', '星夜紫'].indexed)
                          ChoiceChip(
                            label: Text(label),
                            selected: prefs.theme == i,
                            onSelected: prefs.busy
                                ? null
                                : (_) => prefs.change('theme', i),
                          ),
                      ],
                    ),
                  ),
                  if (prefs.theme == 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('早上 7 点亮起，晚上 7 点入夜'),
                    ),
                  toggle('今日灵感', '在首页显示拍照、录像和感谢录音提示', 'ideas', prefs.ideas),
                ],
              ),
            ),
            section('资料保护'),
            Card(
              child: Column(
                children: [
                  toggle(
                    '应用锁',
                    '启动和从后台返回时，使用手机锁屏密码或系统支持的生物识别验证。请保留安全锁屏和加密备份。',
                    'lock',
                    prefs.lock,
                  ),
                  if (prefs.lock)
                    const ListTile(
                      title: Text('屏幕保护已开启'),
                      subtitle: Text('应用锁启用期间隐藏最近任务预览，并限制截屏和录屏。'),
                    )
                  else
                    toggle('屏幕保护', '隐藏最近任务预览，限制截屏和录屏。', 'shield', prefs.shield),
                  if (prefs.error != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        prefs.error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
            section('备份提醒'),
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('有未备份的变化时，在首页轻声提醒。不会自动上传或推送通知。'),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final d in [7, 14, 30, 0])
                          ChoiceChip(
                            label: Text(d == 0 ? '关闭' : '$d 天'),
                            selected: prefs.days == d,
                            onSelected: prefs.busy
                                ? null
                                : (_) => prefs.change('days', d),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const Center(child: LifeMark()),
            const SizedBox(height: 8),
            const Text(
              'Life Director 手记  ·  1.2.2',
              textAlign: TextAlign.center,
            ),
            const Text('本地记录，手动加密备份', textAlign: TextAlign.center),
            TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (page) =>
                      Opening(replay: true, onEnter: () => Navigator.pop(page)),
                ),
              ),
              child: const Text('关于 Life Director · 重看序言'),
            ),
          ],
        ),
      ),
    );
  }
}
