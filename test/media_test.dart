import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late JournalDatabase db;
  late EntryRepository repo;
  late File original;
  late File second;
  final taken = exifTime('2021:06:07 00:30:00', '+08:00')!;

  // Android's decoder is replaced by fixed metadata. File IO, hashing, Drift
  // transactions, triggers and restarts all use the production implementation.
  Future<Inspection> inspect(File file, bool audio) async =>
      (taken: audio ? null : taken, duration: audio ? 3210 : null);

  Future<void> open() async {
    db = await JournalDatabase.open(file: File('${dir.path}/library/life.db'));
    repo = EntryRepository(db);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('life-media-');
    original = await File('${dir.path}/first.JPG').writeAsBytes([1, 2, 3]);
    second = await File('${dir.path}/second.png').writeAsBytes([4, 5]);
    await open();
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('相册多选使用首图日期并独立存储，重启后追加语音保持日期和顺序', () async {
    final op = await repo.beginCapture(Capture.gallery);
    await op.select([original, second]);
    await repo.commitCapture(op, inspect: inspect);
    await original.delete();
    await db.close();
    await open();
    final entry = (await repo.list()).single;
    expect(entry.note.isEmpty, isTrue);
    expect(entry.note.wallTime, DateTime.utc(2021, 6, 7, 0, 30));
    expect(entry.note.offsetMinutes, 480);
    expect(entry.media.length, 2);
    expect(await entry.media.first.file.readAsBytes(), [1, 2, 3]);
    expect(await entry.media.last.file.readAsBytes(), [4, 5]);
    final row = await db
        .customSelect('SELECT * FROM media_assets WHERE position=0')
        .getSingle();
    expect(row.read<int>('byte_size'), 3);
    expect(row.read<String>('sha256'), sha256.convert([1, 2, 3]).toString());
    final voice = await repo.beginCapture(Capture.voice, entryId: entry.id);
    await voice.recording.writeAsBytes([8, 9]);
    await voice.select([voice.recording]);
    await repo.commitCapture(voice, inspect: inspect);
    final updated = (await repo.list()).single;
    expect(updated.id, entry.id);
    expect(updated.note.occurredAt, taken.occurredAt);
    expect(updated.media.last.audio, isTrue);
    expect(updated.media.last.durationMs, 3210);
    expect(updated.media.length, 3);
    expect(await updated.media.last.file.readAsBytes(), [8, 9]);
    expect(await voice.folder.exists(), isFalse);
    await repo.save(Note.at(DateTime.now(), body: '补充文字'), id: entry.id);
    await repo.save(taken, id: entry.id);
    expect((await repo.list()).single.media.length, 3);
  });

  test('相机返回前重启仍绑定旧记录，不影响文字、草稿和其他记录', () async {
    final text = Note.at(DateTime(2020), body: '旧记录');
    final id = await repo.save(text);
    await repo.writeDraft(id, Note.at(DateTime.now(), body: '旧草稿'));
    await repo.beginCapture(Capture.camera, entryId: id);
    await db.close();
    await open();
    await repo.save(Note.at(DateTime.now(), body: '新记录'));
    final op = (await repo.pendingCapture())!;
    expect(op.entryId, id);
    await op.select([original]);
    await repo.commitCapture(op, inspect: inspect);
    final rows = await repo.list();
    expect(rows.length, 2);
    expect(rows.first.media, isEmpty);
    expect(rows.last.note.body, '旧记录');
    expect(rows.last.note.occurredAt, text.occurredAt);
    expect(rows.last.media.length, 1);
    expect((await repo.draft(id))!.body, '旧草稿');
  });

  test('整批入库失败不产生空卡片，重启后使用原件重试且不会重复', () async {
    final op = await repo.beginCapture(Capture.gallery);
    await op.select([original, second]);
    final request = await op.request.readAsBytes();
    final manifest = await op.manifest.readAsBytes();
    await db.customStatement('''
      CREATE TRIGGER simulate_failure BEFORE INSERT ON media_assets
      WHEN NEW.position = 1 BEGIN SELECT RAISE(ABORT, 'failure'); END;
    ''');
    await expectLater(
      repo.commitCapture(op, inspect: inspect),
      throwsA(isA<Exception>()),
    );
    expect(await repo.list(), isEmpty);
    expect(await db.customSelect('SELECT * FROM local_changes').get(), isEmpty);
    await db.customStatement('DROP TRIGGER simulate_failure');
    await original.delete();
    await second.delete();
    await db.close();
    await open();
    await repo.commitCapture((await repo.pendingCapture())!, inspect: inspect);
    // Simulate process death just after COMMIT, before removal of the manifest.
    await op.folder.create();
    await op.request.writeAsBytes(request);
    await op.manifest.writeAsBytes(manifest);
    await repo.commitCapture((await repo.pendingCapture())!, inspect: inspect);
    expect((await repo.list()).single.media.length, 2);
    expect(await repo.pendingCapture(), isNull);
  });

  test('取消、源文件丢失及目标已删除均不破坏旧记录', () async {
    final id = await repo.save(Note.at(DateTime.now(), body: '保留'));
    final cancel = await repo.beginCapture(Capture.camera);
    await repo.discardCapture(cancel);
    final op = await repo.beginCapture(Capture.gallery, entryId: id);
    await op.select([original, File('${dir.path}/missing.png')]);
    await expectLater(
      repo.commitCapture(op, inspect: inspect),
      throwsA(isA<FileSystemException>()),
    );
    await repo.discardCapture(op);
    expect((await repo.list()).single.media, isEmpty);
    final voice = await repo.beginCapture(Capture.voice, entryId: id);
    await voice.select([original]);
    await repo.setTrashed(id, true);
    await expectLater(
      repo.commitCapture(voice, inspect: inspect),
      throwsStateError,
    );
    await repo.discardCapture(voice);
    expect(await original.exists(), isTrue);
    expect((await repo.list(trash: true)).single.note.body, '保留');
    expect(
      await Directory('${dir.path}/library/media').list().toList(),
      isEmpty,
    );
  });

  test('回收站保留文件，永久删除仅清理私有副本', () async {
    final op = await repo.beginCapture(Capture.camera);
    await op.select([original]);
    await repo.commitCapture(op, inspect: inspect);
    final entry = (await repo.list()).single;
    final local = entry.media.single.file;
    await expectLater(repo.purge(entry.id), throwsStateError);
    await repo.resumePurges();
    await repo.setTrashed(entry.id, true);
    expect(await local.exists(), isTrue);
    await repo.setTrashed(entry.id, false);
    expect(
      (await repo.getEntry(entry.id))!.media.single.id,
      entry.media.single.id,
    );
    await repo.setTrashed(entry.id, true);
    await repo.purge(entry.id);
    expect(await local.exists(), isFalse);
    expect(await original.exists(), isTrue);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });

  test('追加视频、重排、单独移除、恢复和永久删除保留原记录时间', () async {
    final first = await repo.beginCapture(Capture.gallery);
    await first.select([original]);
    await repo.commitCapture(first, inspect: inspect);
    final entry = (await repo.list()).single;
    final image = entry.media.single;
    await expectLater(
      repo.setRemoved(entry.id, image.id, true),
      throwsStateError,
    );
    final clip = await repo.beginCapture(Capture.video, entryId: entry.id);
    await clip.select([second]);
    await repo.commitCapture(clip, inspect: inspect);
    final video = (await repo.attachments(entry.id)).last;
    expect(video.video, isTrue);
    expect(video.durationMs, 3210);
    await repo.moveAttachment(entry.id, video.id, -1);
    expect((await repo.attachments(entry.id)).first.id, video.id);
    await repo.setRemoved(entry.id, video.id, true);
    expect((await repo.list()).single.media.single.id, image.id);
    expect(await video.file.exists(), isTrue);
    await repo.setRemoved(entry.id, video.id, false);
    expect((await repo.list()).single.media.first.id, video.id);
    await repo.setRemoved(entry.id, image.id, true);
    await repo.purgeAttachment(entry.id, image.id);
    expect(await image.file.exists(), isFalse);
    expect(await original.exists(), isTrue);
    expect((await repo.list()).single.note.occurredAt, entry.note.occurredAt);
  });

  test('分类、组合标签、搜索及删除标签后记录仍在', () async {
    final id = await repo.save(Note.at(DateTime.now(), title: '存档'));
    final game = await repo.saveLabel(LabelKind.category, '游戏');
    final end = await repo.saveLabel(LabelKind.tag, '通关');
    final weekend = await repo.saveLabel(LabelKind.tag, '周末');
    final filter = LabelFilter(category: game, tags: [end, weekend]);
    await repo.organize(id, LabelFilter(category: game, tags: [end]));
    expect(await repo.list(filter: filter), isEmpty);
    await repo.organize(id, filter);
    expect((await repo.list(filter: filter)).single.tags.length, 2);
    expect((await repo.list(query: '游戏')).single.id, id);
    await repo.saveLabel(LabelKind.tag, '结局', id: end.id);
    expect((await repo.list(query: '结局')).single.id, id);
    await repo.deleteLabel(LabelKind.tag, end.id);
    await repo.deleteLabel(LabelKind.category, game.id);
    final entry = (await repo.list()).single;
    expect(entry.category, isNull);
    expect(entry.tags.single, weekend);
  });

  test('月历和照片墙按原始日期取封面，跳过已移除附件和回收站', () async {
    final op = await repo.beginCapture(Capture.gallery);
    await op.select([original, second]);
    await repo.commitCapture(op, inspect: inspect);
    final day = DateTime.utc(2021, 6, 7);
    final items = await repo.monthPhotos(day);
    expect(items.length, 2);
    final id = op.entryId;
    Future<DayPreview?> preview() async =>
        (await repo.monthDays(day))[day.millisecondsSinceEpoch];
    expect((await preview())!.cover!.id, items.first.id);
    await repo.setRemoved(id, items.first.id, true);
    expect((await repo.monthPhotos(day)).single.id, items.last.id);
    expect((await preview())!.cover!.id, items.last.id);
    await repo.setTrashed(id, true);
    expect(await preview(), isNull);
    expect(await repo.monthPhotos(day), isEmpty);
    expect((await repo.memories(0)).total, 0);
  });

  test('无效拍摄时间回退，不将跨日时区错误归到前一天', () {
    expect(exifTime('2026:02:31 08:00:00', null), isNull);
    expect(exifTime(null, null), isNull);
    expect(
      taken.occurredAt,
      DateTime.utc(2021, 6, 6, 16, 30).millisecondsSinceEpoch,
    );
  });
}
