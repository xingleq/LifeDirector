import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/timeline/backup_page.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const storage = MethodChannel('app.lifedirector.mobile/storage');
  const picker = MethodChannel('app.lifedirector.mobile/backup');
  const uuid = '12345678-1234-4123-8123-123456789012';
  const restored = 'restore-$uuid';
  late Directory root, libraries;
  late File marker;
  Directory dir(String name) => Directory(p.join(libraries.path, name));
  File database(String name) => File(p.join(dir(name).path, 'life.db'));
  Future<void> seed(String name) async {
    final repo = EntryRepository(
      await JournalDatabase.open(file: database(name)),
    );
    try {
      await repo.save(Note.at(DateTime(2026, 1, 1), title: name));
      await repo.writeDraft(null, Note.at(DateTime(2026), body: '草稿'));
    } finally {
      await repo.close();
    }
  }

  Future<String> opened() async {
    final repo = EntryRepository(await JournalDatabase.open());
    try {
      expect((await repo.draft(null))!.body, '草稿');
      return (await repo.list()).single.note.title;
    } finally {
      await repo.close();
    }
  }

  Future<void> select(String name, [String? previous]) => marker.writeAsString(
    jsonEncode({'current': name, 'previous': previous}),
    flush: true,
  );
  setUp(() async {
    root = await Directory.systemTemp.createTemp('ld-recovery-');
    libraries = Directory(p.join(root.path, 'libraries'));
    marker = File(p.join(root.path, 'active'));
    messenger.setMockMethodCallHandler(storage, (call) async {
      expect(call.method, 'noBackupDirectory');
      return root.path;
    });
    messenger.setMockMethodCallHandler(picker, (_) async => null);
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(storage, null);
    messenger.setMockMethodCallHandler(picker, null);
    await root.delete(recursive: true);
  });

  test('首次启动登记主库，再次启动读取同一份记录', () async {
    final repo = EntryRepository(await JournalDatabase.open());
    await repo.save(Note.at(DateTime(2026), title: 'main'));
    await repo.writeDraft(null, Note.at(DateTime(2026), body: '草稿'));
    await repo.close();
    expect(jsonDecode(await marker.readAsString())['current'], 'main');
    expect(await opened(), 'main');
  });

  test('恢复后丢失标识，单一有效库能跨重启自动找回', () async {
    await seed(restored);
    expect(await opened(), restored);
    expect(await opened(), restored);
    expect(await dir('main').exists(), isFalse);
    expect(jsonDecode(await marker.readAsString())['current'], restored);
  });

  test('多库、坏标识、失效路径与越界路径均不自动覆盖，手动核对后可切换', () async {
    await seed('main');
    await seed(restored);
    for (final value in [
      null,
      '{',
      '{"current":"restore-00000000-0000-0000-0000-000000000000"}',
      '{"current":"../main"}',
      '{"current":"main","previous":"main"}',
    ]) {
      if (value != null) await marker.writeAsString(value);
      for (int n = 0; n < 2; n++) {
        await expectLater(JournalDatabase.open(), throwsA(anything));
        expect(await database('main').exists(), isTrue);
        expect(await database(restored).exists(), isTrue);
      }
    }
    expect(
      (await localLibraries(libraries)).map((c) => c.name),
      unorderedEquals(['main', restored]),
    );
    await expectLater(
      recoverLocalLibrary(libraries, '../main'),
      throwsStateError,
    );
    await recoverLocalLibrary(libraries, restored);
    expect(await opened(), restored);
    final repo = EntryRepository(await JournalDatabase.open());
    try {
      expect((await repo.otherLibraries()).single.name, 'main');
      await repo.openOtherLibrary('main');
      expect((await repo.list()).single.note.title, 'main');
      await repo.previousLibrary(remove: false);
      expect((await repo.list()).single.note.title, restored);
    } finally {
      await repo.close();
    }
  });

  test('无效、空白或未完全恢复的库不作为空库打开，不清理文件', () async {
    await seed(restored);
    final manifest = File(p.join(dir(restored).path, 'manifest.json'));
    await manifest.writeAsString('{}');
    await expectLater(JournalDatabase.open(), throwsStateError);
    expect(await localLibraries(libraries), isEmpty);
    await manifest.delete();
    for (final bytes in [
      <int>[],
      [1, 2, 3],
    ]) {
      await database(restored).writeAsBytes(bytes);
      await expectLater(JournalDatabase.open(), throwsStateError);
      expect(await database(restored).readAsBytes(), bytes);
      expect(await dir('main').exists(), isFalse);
    }
  });

  for (final prefix in ['export', 'retired']) {
    test('$prefix 旧库已改名但标识未更新，重启可继续导入和重复清理', () async {
      await seed('main');
      await seed(restored);
      await select(restored, 'main');
      final retired = await dir('main').rename(dir('$prefix-$uuid').path);
      final repo = EntryRepository(await JournalDatabase.open());
      try {
        expect((await repo.backupStatus()).hasPrevious, isFalse);
        expect(await retired.exists(), prefix == 'export');
        await repo.previousLibrary(remove: true);
        expect(await repo.restoreBackup('test', (_) async => true), isFalse);
      } finally {
        await repo.close();
      }
      expect(await opened(), restored);
    });
  }

  test('正常启动只回收专用临时目录，保留未指向的已恢复库和原始备份目录', () async {
    await seed('main');
    await seed(restored);
    await select('main');
    for (final prefix in ['snapshot', 'incoming', 'retired', 'export']) {
      await dir('$prefix-$uuid').create();
    }
    expect(await opened(), 'main');
    expect(await database(restored).exists(), isTrue);
    for (final prefix in ['snapshot', 'incoming', 'retired', 'export']) {
      expect(await dir('$prefix-$uuid').exists(), prefix == 'export');
    }
  });

  test('清理旧库在改名前失败时旧库可读，改名后写标识失败可重试', () async {
    await seed('main');
    await seed(restored);
    await select(restored, 'main');
    final repo = EntryRepository(await JournalDatabase.open());
    try {
      await select('main', restored);
      await expectLater(repo.previousLibrary(remove: true), throwsStateError);
      expect(await database(restored).exists(), isTrue);
      expect(await database('main').exists(), isTrue);
      await select(restored, 'main');
      final obstruction = await Directory('${marker.path}.tmp').create();
      await expectLater(
        repo.previousLibrary(remove: true),
        throwsA(isA<FileSystemException>()),
      );
      await obstruction.delete();
      await repo.previousLibrary(remove: true);
      expect((await repo.backupStatus()).hasPrevious, isFalse);
    } finally {
      await repo.close();
    }
    expect(await opened(), restored);
    expect(await dir('main').exists(), isFalse);
  });

  testWidgets('恢复页保留重试和加密恢复入口，取消不改动标识', (tester) async {
    await tester.runAsync(() async {
      await seed(restored);
      await marker.writeAsString('bad');
    });
    await tester.pumpWidget(MaterialApp(home: LibraryRecovery(onRetry: () {})));
    expect(find.text('重新打开'), findsOneWidget);
    await tester.tap(find.text('从备份恢复'));
    // The indeterminate progress bar behind the dialog never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('输入备份密码'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(marker.readAsStringSync(), 'bad');
  });
}
