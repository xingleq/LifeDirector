import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/opening.dart';
import 'package:life_director/preferences.dart';
import 'package:life_director/timeline/moods.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const picker = MethodChannel('app.lifedirector.mobile/backup');
  const storage = MethodChannel('app.lifedirector.mobile/storage');
  late Directory root;
  late File file;
  late EntryRepository repo;
  final day = DateTime.utc(2024, 5, 12);
  const lib = 'abcdefff-1111-2222-3333-123456789012';
  void legacy(File f, {bool extra = false}) {
    f.parent.createSync(recursive: true);
    final db = sqlite3.open(f.path);
    try {
      db.execute(File('docs/schema-v1.sql').readAsStringSync());
      db.execute("INSERT INTO library_info VALUES(1,'$lib')");
      db.execute(
        "INSERT INTO entries(id,occurred_at,offset_minutes,created_at,updated_at,title) VALUES('old',0,0,0,0,'旧手记')",
      );
      db.execute("INSERT INTO text_drafts VALUES('old','old',0,0,'我的草稿','')");
      if (extra) db.execute('CREATE TABLE entry_traits(x)');
    } finally {
      db.close();
    }
  }

  Future<void> open() async {
    repo = EntryRepository(await JournalDatabase.open(file: file));
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ld-v11-');
    file = File('${root.path}/libraries/main/life.db');
    legacy(file);
    await open();
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(picker, null);
    messenger.setMockMethodCallHandler(storage, null);
    await repo.close();
    await root.delete(recursive: true);
  });
  test('V1 升级保留库标识、原手记和草稿，遇到冲突原子回滚', () async {
    final old = await repo.getEntry('old');
    expect(old!.favorite || old.firstTime || old.private, false);
    expect((await repo.draft('old'))!.title, '我的草稿');
    final db = sqlite3.open(file.path);
    expect(db.userVersion, 3);
    expect(
      db.select('SELECT library_id FROM library_info').single.values.single,
      lib,
    );
    db.close();
    final conflict = File('${root.path}/conflict.db');
    legacy(conflict, extra: true);
    await expectLater(JournalDatabase.open(file: conflict), throwsA(anything));
    final after = sqlite3.open(conflict.path);
    expect(after.userVersion, 1);
    expect(
      after
          .select('PRAGMA table_info(entries)')
          .any((r) => r['name'] == 'favorite'),
      false,
    );
    after.close();
  });
  for (final version in [1, 2]) {
    test('V$version 备份按原结构和清单校验，确认后升级，拒绝篡改的版本号', () async {
      var tamper = true;
      messenger.setMockMethodCallHandler(picker, (_) async => 'test');
      messenger.setMockMethodCallHandler(storage, (c) async {
        final dir = c.arguments['folder'];
        final f = File('$dir/life.db');
        legacy(f);
        if (version == 2) {
          final db = sqlite3.open(f.path);
          db.execute(
            File('lib/data/schema_v2.dart').readAsStringSync().split("'''")[1],
          );
          db.close();
        }
        final size = await f.length();
        await File('$dir/manifest.json').writeAsString(
          jsonEncode({
            'format': 1,
            'schema': tamper ? 3 : version,
            'library': lib,
            'snapshot': lib,
            'created': 1,
            'revision': 1,
            'records': 1,
            'start': 0,
            'end': 0,
            'bytes': size,
            'files': [
              {
                'path': 'life.db',
                'size': size,
                'sha256': sha256.convert(await f.readAsBytes()).toString(),
              },
            ],
          }),
        );
        return null;
      });
      await expectLater(
        repo.restoreBackup('test', (_) async => true),
        throwsFormatException,
      );
      tamper = false;
      expect(
        await repo.restoreBackup(
          'test',
          (info) async => info.manifest['schema'] == version,
        ),
        true,
      );
      await repo.mark('old', favorite: true);
      expect(
        (await repo.list(collection: Collection.favorites)).single.note.title,
        '旧手记',
      );
      expect((await repo.draft('old'))!.title, '我的草稿');
    });
  }
  test('心情、声音及私密标记跨重启保存，私密记录不出现在公共入口', () async {
    final id = await repo.save(
      Note.at(day, title: '不公开'),
      traits: const Traits([Mood.calm, Mood.happy], ['充实']),
    );
    final op = await repo.beginCapture(Capture.voice, entryId: id);
    await op.recording.writeAsBytes([1, 2, 3]);
    await op.select([op.recording]);
    await repo.commitCapture(
      op,
      inspect: (_, _) async => (duration: 800, taken: null),
    );
    final audio = (await repo.sounds()).single;
    await repo.renameSound(
      audio.media.id,
      title: '海风',
      category: '自然',
      favorite: true,
    );
    expect((await repo.sounds()).single.media.audioTitle, '海风');
    expect((await repo.moodDays(day))[12], [Mood.calm, Mood.happy]);
    final tag = await repo.saveLabel(LabelKind.tag, '只在私密中');
    final cat = await repo.saveLabel(LabelKind.category, '仅自己');
    await repo.organize(id, LabelFilter(category: cat, tags: [tag]));
    await repo.mark(id, favorite: true, firstTime: true);
    expect((await repo.statistics(2024)).firsts, 1);
    await repo.mark(id, private: true);
    expect((await repo.statistics(2024)).firsts, 0);
    expect(await repo.labels(LabelKind.tag), isEmpty);
    expect(await repo.labels(LabelKind.category), isEmpty);
    expect(await repo.labels(LabelKind.tag, private: true), [tag]);
    await repo.close();
    await open();
    expect(await repo.getEntry(id), isNull);
    expect(await repo.list(query: '不公开'), isEmpty);
    expect(await repo.list(collection: Collection.firsts), isEmpty);
    expect(await repo.list(collection: Collection.favorites), isEmpty);
    expect(await repo.anniversaryCount(DateTime.utc(2026, 5, 12)), 0);
    expect((await repo.memories(0)).total, 1);
    expect(await repo.monthDays(day), isEmpty);
    expect(await repo.sounds(), isEmpty);
    expect(await repo.moodDays(day), isEmpty);
    expect((await repo.statistics(2024)).count, 0);
    expect(await repo.storedItems(StorageGroup.active), isEmpty);
    final hidden = (await repo.list(collection: Collection.private)).single;
    expect(hidden.media.single.audioFavorite, true);
    expect(hidden.traits.states, ['充实']);
    await repo.setTrashed(id, true);
    expect(await repo.list(trash: true), isEmpty);
    expect(await repo.storedItems(StorageGroup.trash), isEmpty);
    await repo.purge(id);
    expect(await repo.labels(LabelKind.tag), isEmpty);
    expect((await repo.backupStatus()).changes['entry.purge'], 1);
  });
  test('相册分组按拍摄日、自动跳重、补日期、追加、重启重试均不重复建档', () async {
    final op = await repo.beginCapture(Capture.album);
    final pics = [
      for (int i = 0; i < 4; i++)
        await File('${root.path}/$i.jpg').writeAsBytes([i % 3]),
    ];
    await op.select(pics);
    final plan = await repo.previewAlbum(
      op,
      inspect: (f, _) async => (
        duration: null,
        taken: f.path.endsWith('2.jpg') ? null : Note.at(day),
      ),
    );
    expect(plan.photos.last.duplicate, true);
    expect(plan.selected.length, 3);
    await expectLater(repo.confirmAlbum(op, plan), throwsStateError);
    plan.photos[2].date = DateTime.utc(2024, 5, 13);
    final id = await repo.save(Note.at(day, title: '追加'));
    plan.targets[day] = id;
    await repo.confirmAlbum(op, plan);
    await repo.close();
    await open();
    final pending = (await repo.pendingCapture())!;
    await expectLater(
      repo.importAlbum(
        pending,
        progress: (n, _) {
          if (n == 1) throw StateError('中断');
        },
      ),
      throwsStateError,
    );
    expect((await repo.getEntry(id))!.media, isEmpty);
    expect(await repo.importAlbum(pending), 3);
    expect((await repo.getEntry(id))!.media.length, 2);
    expect(
      (await repo.list(day: DateTime.utc(2024, 5, 13))).single.media.length,
      1,
    );
    expect(await repo.pendingCapture(), isNull);
    await repo.mark(id, private: true);
    final check = await repo.beginCapture(Capture.album);
    await check.select([pics[0], pics[2]]);
    final again = await repo.previewAlbum(
      check,
      inspect: (_, _) async => (duration: null, taken: Note.at(day)),
    );
    expect(again.photos.map((x) => x.duplicate), [false, true]);
    await repo.discardCapture(check);
    expect(await pics[0].exists(), true);
  });
  test('未开启全局锁时进入私密页也必须验证，退后台重新上锁', () async {
    const channel = MethodChannel('v11.mock.private');
    var verified = false;
    final prefs = JournalPreferences(channel: channel);
    messenger.setMockMethodCallHandler(
      channel,
      (c) async => switch (c.method) {
        'read' => {'lock': false},
        'unlock' => verified,
        'privatePage' || 'welcomed' => true,
        _ => false,
      },
    );
    addTearDown(() {
      prefs.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await prefs.load();
    expect(prefs.welcomed, false);
    await prefs.change('welcomed', true);
    expect(prefs.welcomed, true);
    expect(await prefs.verify(), false);
    verified = true;
    expect(await prefs.verify(), true);
    await prefs.protectPrivate(true);
    prefs.background();
    expect(prefs.locked, true);
    await prefs.change('unlock');
    await prefs.protectPrivate(false);
    prefs.background();
    expect(prefs.locked, false);
  });
  test('一张损坏的照片不阻塞其余照片，取消后无新记录', () async {
    final op = await repo.beginCapture(Capture.album);
    final bad = await File('${root.path}/bad.jpg').create();
    final ok = await File('${root.path}/ok.jpg').writeAsBytes([1, 2, 3]);
    await op.select([bad, ok]);
    final plan = await repo.previewAlbum(
      op,
      inspect: (_, _) async => (duration: null, taken: Note.at(day)),
    );
    expect(plan.unreadable, 1);
    expect(plan.bytes, 3);
    await repo.discardCapture(op);
    expect((await repo.list()).length, 1);
    expect(await ok.exists(), true);
  });
  testWidgets('欢迎页保留三行原文，彩铅面板支持二选和自定义状态', (t) async {
    var pressed = false;
    await t.pumpWidget(
      MaterialApp(home: Opening(onEnter: () => pressed = true)),
    );
    expect(find.bySemanticsLabel('生活没有剧本，但你可以决定，哪些瞬间值得被留下。'), findsOneWidget);
    await t.tap(find.text('开始记录'));
    expect(pressed, true);
    Traits? selected;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await pickTraits(context, const Traits());
              },
              child: const Text('选择'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('选择'));
    await t.pumpAndSettle();
    expect(find.byType(MoodIcon), findsNWidgets(12));
    await t.enterText(find.byType(TextFormField), '远足');
    for (final name in ['开心', '平静', '充实', '确认选择']) {
      await t.ensureVisible(find.text(name));
      await t.pumpAndSettle();
      await t.tap(find.text(name));
      await t.pumpAndSettle();
    }
    expect(selected!.moods, [Mood.happy, Mood.calm]);
    expect(selected!.states, ['充实', '远足']);
  });
}
