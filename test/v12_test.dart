import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/main.dart';
import 'package:life_director/timeline/stories.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final schema = File('docs/schema-v1.sql').readAsStringSync();
  final day = DateTime(2024, 2, 29), later = DateTime(2025, 2, 28);
  group('1.2 故事和时光胶囊', () {
    late EntryRepository repo;
    late Directory root;
    late File file;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('life12-');
      file = File('${root.path}/libraries/main/life.db');
      repo = EntryRepository(await JournalDatabase.open(file: file));
    });
    tearDown(() async {
      await repo.close();
      await root.delete(recursive: true);
    });

    test('私密、移除、仅手动状态隐藏封面，源文件损坏时保留草稿原文', () async {
      final op = await repo.beginCapture(Capture.gallery);
      final source = await File(
        '${root.path}/photo.jpg',
      ).writeAsBytes([2, 5, 8]);
      await op.select([source]);
      await repo.commitCapture(
        op,
        inspect: (_, _) async => (taken: null, duration: null),
      );
      final e = op.entryId;
      final photo = (await repo.getEntry(e))!.media.single;
      final s = await repo.saveStory(StoryKind.chapter, '春天');
      final p = await repo.saveStory(StoryKind.person, '小花');
      await repo.setEntryStories(e, {s, p});
      await repo.storyCover(s, photo.id);
      expect((await repo.storyDetail(s)).story.coverId, photo.id);
      await repo.mark(e, private: true);
      expect((await repo.storyDetail(s)).story.coverId, isNull);
      await repo.mark(e, private: false);
      await repo.saveStory(StoryKind.person, '小花', id: p, manual: true);
      repo.rememberStory(p);
      repo.rememberStory(s);
      expect((await repo.recentStories()).single.id, s);
      expect((await repo.storyDetail(s)).photos, isEmpty);
      await repo.unlink(p, e);
      expect((await repo.storyDetail(s)).photos.single.id, photo.id);
      final letter = await repo.writeLetter('我', '保留原文', later);
      await photo.file.writeAsBytes([4, 5, 6]);
      await expectLater(
        repo.excerpt(letter, e, {photo.id}, text: true),
        throwsFormatException,
      );
      expect((await repo.letterContent(letter)).body, '保留原文');
      expect((await repo.letterContent(letter)).media, isEmpty);
      expect((await photo.file.parent.list().toList()).length, 1);
      await repo.save(Note.at(day, title: '记录'), id: e);
      await repo.setRemoved(e, photo.id, true);
      expect((await repo.storyDetail(s)).story.coverId, isNull);
    });

    test('V2 迁移保留版本序号上界和旧的私密手记', () async {
      final prior = File('${root.path}/v2.db');
      final db = sql.sqlite3.open(prior.path);
      db.execute(schema);
      db.execute(
        File('lib/data/schema_v2.dart').readAsStringSync().split("'''")[1],
      );
      db.execute(
        "INSERT INTO entries(id,occurred_at,offset_minutes,created_at,updated_at,is_private,title) VALUES('v2',0,0,0,0,1,'旧私密')",
      );
      db.execute(
        "UPDATE sqlite_sequence SET seq=500 WHERE name='local_changes'",
      );
      db.close();
      final r = EntryRepository(await JournalDatabase.open(file: prior));
      expect(
        (await r.list(collection: Collection.private)).single.note.title,
        '旧私密',
      );
      await r.saveStory(StoryKind.person, '妈妈');
      await r.close();
      final upgraded = sql.sqlite3.open(prior.path);
      expect(upgraded.userVersion, 3);
      expect(
        upgraded
            .select('SELECT max(revision) FROM local_changes')
            .single
            .values
            .single,
        501,
      );
      upgraded.close();
    });
    test('重叠章节、标记、仅手动、私密和回收站', () async {
      final e = await repo.save(Note.at(day, title: '生日'));
      final s = await repo.saveStory(StoryKind.chapter, '春天'),
          p = await repo.saveStory(StoryKind.person, '妈妈', manual: true);
      final w = await repo.saveStory(StoryKind.wish, '旅行');
      await repo.setEntryStories(e, {p, w, s});
      await repo.milestone(s, e, true);
      await repo.addEntries(s, [e, e]);
      expect((await repo.storyDetail(s)).highlights, {e});
      expect(await repo.entryStories(e), {p, w, s});
      expect((await repo.memories(0)).total, 0);
      expect(await repo.anniversaryCount(DateTime(2028, 2, 29)), 0);
      expect((await repo.list(from: day, through: day)).length, 1);
      expect((await repo.list(from: later)), isEmpty);
      await repo.mark(e, private: true);
      expect((await repo.storyDetail(s)).entries, isEmpty);
      expect((await repo.stories()).every((a) => a.count == 0), true);
      await expectLater(repo.setEntryStories(e, {}), throwsStateError);
      await repo.mark(e, private: false);
      await repo.deleteStory(p);
      expect((await repo.memories(0)).total, 1);
      await repo.setTrashed(e, true);
      expect((await repo.storyDetail(s)).highlights, isEmpty);
      await repo.setTrashed(e, false);
      expect((await repo.storyDetail(s)).highlights, {e});
      await repo.deleteStory(s);
      expect(await repo.getEntry(e), isNotNull);
    });
    test('保存手记与完成愿望原子提交，撤销保留第一次', () async {
      final w = await repo.saveStory(StoryKind.wish, '去看海');
      final s = (await repo.stories()).single;
      final e = await repo.save(
        Note.at(day, title: '实现了'),
        associate: (id) =>
            repo.finishStory(s, day, '蓝色', entry: id, first: true),
      );
      expect((await repo.storyDetail(w)).highlights, {e});
      await expectLater(
        repo.save(
          Note.at(day, title: '不该保存'),
          associate: (id) => repo.finishStory(s, day, '', entry: id),
        ),
        throwsStateError,
      );
      expect((await repo.list()).length, 1);
      await repo.reopenStory(w, pause: true);
      expect((await repo.storyDetail(w)).highlights, isEmpty);
      expect((await repo.getEntry(e))!.firstTime, true);
      await repo.reopenStory(w);
      await repo.finishStory(s, day, '');
      expect((await repo.list()).length, 1);
    });
    test('音频单独归人，摘录校验后删除源手记，开信、回信和永久清理', () async {
      final e = await repo.save(Note.at(day, title: '生日'));
      final p = await repo.saveStory(StoryKind.person, '爸爸');
      final op = await repo.beginCapture(Capture.voice, entryId: e);
      await op.recording.writeAsBytes([1, 2, 3]);
      await op.select([op.recording]);
      await repo.commitCapture(
        op,
        inspect: (_, _) async => (duration: 1200, taken: null),
      );
      final audio = (await repo.getEntry(e))!.media.single;
      await repo.addEntries(p, [e]);
      expect((await repo.storyDetail(p)).voices, isEmpty);
      await repo.attributeVoice(p, e, audio.id, true);
      expect((await repo.storyDetail(p)).voices, {audio.id});
      await repo.unlink(p, e);
      await repo.addEntries(p, [e]);
      expect((await repo.storyDetail(p)).voices, isEmpty);
      expect(letterDate(day, 12), DateTime.utc(2025, 2, 28));
      expect(letterDate(DateTime(2024, 1, 31), 1), DateTime.utc(2024, 2, 29));
      final id = await repo.writeLetter('我', '', later);
      await expectLater(repo.sealLetter(id, day), throwsStateError);
      await repo.mark(e, private: true);
      await expectLater(
        repo.excerpt(id, e, {audio.id}, text: true),
        throwsStateError,
      );
      await repo.mark(e, private: false);
      await repo.excerpt(id, e, {audio.id}, text: true);
      final copy = (await repo.letterContent(id)).media.single;
      expect(copy.file.path, isNot(audio.file.path));
      expect((await repo.storageReport()).originals, 6);
      expect((await repo.checkLibrary()).total, 2);
      await repo.sealLetter(id, day);
      await expectLater(
        repo.writeLetter('x', '修改', day, id: id),
        throwsStateError,
      );
      await expectLater(repo.removeLetterAsset(id, copy.id), throwsStateError);
      await expectLater(repo.openLetter(id, day), throwsStateError);
      await repo.setTrashed(e, true);
      await repo.purge(e);
      expect(await repo.sounds(), isEmpty);
      expect((await repo.checkLibrary()).total, 1);
      expect(await repo.dueLetter(day), false);
      expect(await repo.dueLetter(later), true);
      await repo.dismissLetter(later);
      expect(await repo.dueLetter(later), false);
      expect(await repo.dueLetter(DateTime(2025, 3)), true);
      await repo.trashLetter(id, true);
      await expectLater(repo.openLetter(id, later), throwsStateError);
      await repo.trashLetter(id, false);
      await expectLater(repo.letterContent(id), throwsStateError);
      await repo.openLetter(id, later);
      final d = await repo.letterContent(id);
      expect(d.body, '生日');
      expect(await d.media.single.file.readAsBytes(), [1, 2, 3]);
      final reply = await repo.save(
        Note.at(later, title: '回信'),
        associate: (v) => repo.replyLetter(id, v),
      );
      expect((await repo.letterContent(id)).reply!.id, reply);
      await repo.mark(reply, private: true);
      expect((await repo.letterContent(id)).reply, isNull);
      await repo.trashLetter(id, true);
      await repo.purgeLetter(id);
      expect(await copy.file.exists(), false);
      expect((await repo.letters(trash: true)), isEmpty);
    });
    test('采集重启后只写入胶囊草稿，不向时间线创建记录', () async {
      final id = await repo.writeLetter('我', '', later);
      final op = await repo.beginCapture(Capture.voice, capsuleId: id);
      await op.recording.writeAsBytes([4, 8]);
      await op.select([op.recording]);
      await repo.close();
      repo = EntryRepository(await JournalDatabase.open(file: file));
      await repo.commitCapture(
        (await repo.pendingCapture())!,
        inspect: (_, _) async => (duration: 4500, taken: null),
      );
      expect(await repo.list(), isEmpty);
      expect((await repo.letterContent(id)).bytes, 2);
      expect((await repo.backupStatus()).bytes, 2);
      expect(await repo.sounds(), isEmpty);
    });
  });
  testWidgets('从旧手记关联人物，再从章节批量选择同一条手记', (t) async {
    t.view.physicalSize = const Size(390, 860);
    t.view.devicePixelRatio = 1;
    final r = EntryRepository(JournalDatabase(NativeDatabase.memory(), schema));
    addTearDown(r.close);
    final entry = await r.save(Note.at(DateTime.now(), title: '全家旅行'));
    final p = await r.saveStory(StoryKind.person, '爸');
    final chapter = await r.saveStory(StoryKind.chapter, '旅途');
    await t.pumpWidget(LifeDirectorApp(repository: r));
    await t.pumpAndSettle();
    Future<void> tap(String name) async {
      final target = find.text(name).last;
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    await tap('全家旅行');
    await tap('关联');
    await tap('爸');
    await tap('保存关联');
    expect(await r.entryStories(entry), {p});
    await tap('回忆');
    await tap('故事');
    await tap('人生章节');
    await tap('旅途');
    await tap('添加已有手记');
    await tap('全家旅行');
    await tap('添加 (1)');
    expect(await r.entryStories(entry), {p, chapter});
    expect((await r.list()).length, 1);
  });
  testWidgets('窄屏故事入口、愿望、时光胶囊封存', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    final r = EntryRepository(JournalDatabase(NativeDatabase.memory(), schema));
    addTearDown(r.close);
    await r.saveStory(StoryKind.wish, '去看海');
    await t.pumpWidget(LifeDirectorApp(repository: r));
    await t.pumpAndSettle();
    Future<void> tap(String text) async {
      final finder = find.text(text).last;
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
      await t.tap(finder);
      await t.pumpAndSettle();
    }

    await tap('回忆');
    await tap('故事');
    await tap('人生愿望清单');
    await tap('去看海');
    await tap('实现了');
    await tap('只标记实现');
    expect((await r.stories()).single.finished, isNotNull);
    for (int i = 0; i < 2; i++) {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
    await tap('时光胶囊');
    await tap('写给未来');
    await t.enterText(find.byType(TextField).last, '未来见');
    await t.pump(const Duration(milliseconds: 550));
    await t.pumpAndSettle();
    await tap('预览封存');
    await tap('确认封存');
    expect((await r.letters()).single.sealed, isNotNull);
    expect(find.text('未来见'), findsNothing);
  });
  testWidgets('到期仅显示通用提示，必须主动拆信', (t) async {
    final r = EntryRepository(JournalDatabase(NativeDatabase.memory(), schema));
    addTearDown(r.close);
    final id = await r.writeLetter('我', '一段很久以前的故事', later);
    await r.sealLetter(id, day);
    await t.pumpWidget(MaterialApp(home: LettersPage(r)));
    await t.pumpAndSettle();
    expect(find.text('一段很久以前的故事'), findsNothing);
    await t.tap(find.text('今天可以拆信了'));
    await t.pumpAndSettle();
    await t.tap(find.text('拆开信件'));
    await t.pumpAndSettle();
    expect(find.text('一段很久以前的故事'), findsOneWidget);
  });
}
