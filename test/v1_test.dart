import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/main.dart';
import 'package:life_director/preferences.dart';
import 'package:life_director/timeline/media_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('app.lifedirector.journal/settings');
  const media = MethodChannel('app.lifedirector.mobile/storage');
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(media, null);
    VideoFrames.clear();
  });

  testWidgets('启动和返回时隐藏手记，取消验证或验证失败都不显示内容', (tester) async {
    var verified = false;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? {'lock': true} : verified,
    );
    final settings = JournalPreferences(channel: channel);
    await tester.pumpWidget(
      PreferencesScope(
        notifier: settings,
        child: const MaterialApp(home: JournalGate(child: Text('私密手记'))),
      ),
    );
    expect(find.text('私密手记'), findsNothing);
    await settings.load();
    await tester.pumpAndSettle();
    await tester.tap(find.text('解锁手记'));
    await tester.pumpAndSettle();
    expect(find.text('私密手记'), findsNothing);
    verified = true;
    await tester.tap(find.text('解锁手记'));
    await tester.pumpAndSettle();
    expect(find.text('私密手记'), findsOneWidget);
    settings.background();
    await tester.pumpAndSettle();
    expect(find.text('私密手记'), findsNothing);
    await settings.change('lock', false);
    expect(settings.lock, isTrue);
  });

  test('隐私设置读取失败时阻止展示，持久化失败保留原设置', () async {
    final settings = JournalPreferences(channel: channel);
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'storage'),
    );
    await settings.load();
    expect(settings.ready, isFalse);
    expect(settings.failed, isTrue);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read'
          ? {'theme': 2, 'days': 14, 'ideas': false}
          : false,
    );
    await settings.load();
    expect(settings.ready, isTrue);
    expect(settings.days, 14);
    expect(settings.ideas, isFalse);
    expect(settings.night(DateTime(2026, 1, 1, 12)), isTrue);
    await settings.change('theme', 1);
    expect(settings.theme, 2);
  });

  testWidgets('首页设置切换主题和灵感开关后立即生效', (tester) async {
    final repo = EntryRepository(
      JournalDatabase(
        NativeDatabase.memory(),
        File('docs/schema-v1.sql').readAsStringSync(),
      ),
    );
    addTearDown(repo.close);
    await tester.pumpWidget(
      LifeDirectorApp(repository: repo, clock: () => DateTime(2026, 1, 1, 12)),
    );
    await tester.pumpAndSettle();
    for (final target in [
      find.byTooltip('更多'),
      find.text('偏好与隐私'),
      find.text('星夜紫'),
      find.text('今日灵感').last,
    ]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('今日灵感'), findsNothing);
    expect(
      Theme.of(tester.element(find.byTooltip('更多'))).brightness,
      Brightness.dark,
    );
  });

  test('备份提醒区分未变更、首次、跨月、仅草稿及关闭', () {
    final now = DateTime(2027, 1, 4);
    final last = DateTime(2026, 12, 28, 23);
    expect(
      BackupStatus(0, last, {}, false, false).reminderDue(now, 7),
      isFalse,
    );
    expect(BackupStatus(0, last, {}, false, true).reminderDue(now, 7), isTrue);
    expect(
      BackupStatus(0, last, {}, false, true).reminderDue(now, 14),
      isFalse,
    );
    const first = BackupStatus(0, null, {'entry.upsert': 1}, false, false);
    expect(first.reminderDue(now, 0), isFalse);
    expect(first.reminderDue(now, 30), isTrue);
  });

  test('大文件存储预检保留安全余量并正确处理超过 4 GiB 的大小', () async {
    const size = (4 << 30) + 17;
    await expectLater(
      ensureSpace(size, available: size + 1),
      throwsA(isA<InsufficientSpace>()),
    );
    await ensureSpace(size, available: size + (32 << 20));
  });

  test('检查包括已移除的原件，识别等长损坏与缺失，停止不改动记录', () async {
    final root = await Directory.systemTemp.createTemp('journal-scan-');
    final repo = EntryRepository(
      await JournalDatabase.open(
        file: await activeFile(Directory('${root.path}/libraries')),
      ),
    );
    try {
      final op = await repo.beginCapture(Capture.gallery);
      final original = await File(
        '${root.path}/test.jpg',
      ).writeAsBytes([1, 2, 3]);
      await op.select([original, original]);
      await repo.commitCapture(
        op,
        inspect: (_, _) async => (duration: null, taken: null),
      );
      final items = await repo.attachments(op.entryId);
      await repo.setRemoved(op.entryId, items.last.id, true);
      expect(await repo.checkLibrary(), (total: 2, missing: 0, damaged: 0));
      await items.last.file.writeAsBytes([3, 2, 1]);
      await items.first.file.delete();
      expect(await repo.checkLibrary(), (total: 2, missing: 1, damaged: 1));
      await expectLater(
        repo.checkLibrary(cancelled: () => true),
        throwsA(isA<CheckCancelled>()),
      );
      expect(await repo.attachments(op.entryId), hasLength(2));
    } finally {
      await repo.close();
      await root.delete(recursive: true);
    }
  });
  test('封面读取合并相同请求，失败可重试，缓存有上限', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(media, (call) async {
      calls++;
      return calls == 1 ? null : Uint8List.fromList([1, 2, 3]);
    });
    expect(await VideoFrames.get('frame'), isNull);
    await Future.wait([VideoFrames.get('frame'), VideoFrames.get('frame')]);
    expect(calls, 2);
    for (var i = 0; i < 32; i++) {
      await VideoFrames.get('f$i');
    }
    await VideoFrames.get('frame');
    expect(calls, 35);
  });
}
