import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late EntryRepository repo;
  late File original;
  Future<MediaItem> attach(String id, Capture kind, int length) async {
    original = await File(
      '${dir.path}/original.jpg',
    ).writeAsBytes(List.filled(length, 2));
    final op = await repo.beginCapture(kind, entryId: id);
    await op.select([original]);
    await repo.commitCapture(
      op,
      inspect: (_, timed) async =>
          (duration: timed ? 73000 : null, taken: null),
    );
    return (await repo.getEntry(id))!.media.last;
  }

  Future<String> save(DateTime d) => repo.save(Note.at(d, title: '记录'));
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ld-05-');
    repo = EntryRepository(
      await JournalDatabase.open(
        file: await activeFile(Directory('${dir.path}/libraries')),
      ),
    );
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });

  test('那年今日按当地月日分页，排除今年、未来、回收站和草稿', () async {
    final first = await repo.save(
      Note(
        '东八区跨年',
        '',
        DateTime.utc(2025, 12, 31, 17).millisecondsSinceEpoch,
        480,
      ),
    );
    final second = await save(DateTime(2020, 1, 1));
    await save(DateTime(2027, 1, 1));
    await save(DateTime(2028, 1, 1));
    await save(DateTime(2025, 12, 31));
    await repo.setTrashed(await save(DateTime(2015, 1, 1)), true);
    await repo.writeDraft(null, Note.at(DateTime(2019, 1, 1), body: '草稿'));
    final today = DateTime(2027, 1, 1);
    expect(await repo.anniversaryCount(today), 2);
    final row = (await repo.anniversaries(today, limit: 1)).single;
    expect(row.id, first);
    expect((await repo.anniversaries(today, after: row)).single.id, second);
  });
  test('闰日只在闰日回顾，不合并至二月底', () async {
    await save(DateTime(2024, 2, 29));
    expect(await repo.anniversaryCount(DateTime(2025, 2, 28)), 0);
    expect(await repo.anniversaryCount(DateTime(2025, 3, 1)), 0);
    expect(await repo.anniversaryCount(DateTime(2028, 2, 29)), 1);
  });
  test('统计按发生日计数，标签与附件不重复放大，时区、连续天数及月界正确', () async {
    final id = await repo.save(
      Note(
        '跨年',
        '',
        DateTime.utc(2025, 12, 31, 17).millisecondsSinceEpoch,
        480,
      ),
    );
    await repo.organize(
      id,
      LabelFilter(
        category: await repo.saveLabel(LabelKind.category, '旅行'),
        tags: [
          await repo.saveLabel(LabelKind.tag, '周末'),
          await repo.saveLabel(LabelKind.tag, '看海'),
        ],
      ),
    );
    await attach(id, Capture.video, 8);
    await attach(id, Capture.voice, 11);
    final photo = await attach(id, Capture.gallery, 27);
    await repo.setRemoved(id, photo.id, true);
    await save(DateTime(2026, 1, 1, 23));
    await save(DateTime(2026, 1, 2));
    await save(DateTime(2026, 1, 4));
    await save(DateTime(2026, 2, 5));
    await repo.setTrashed(await save(DateTime(2026, 1, 3)), true);
    await repo.writeDraft(null, Note.at(DateTime(2026, 1, 3), body: '未提交'));
    final m = await repo.statistics(2026, month: 1);
    expect(m.count, 4);
    expect(m.daily.length, 3);
    expect(m.streak, 2);
    expect(m.tags.length, 2);
    expect(m.categories.first.count, 3);
    expect(m.media['video']?.duration, 73000);
    expect(m.media['audio']?.bytes, 11);
    expect(m.media['photo'], isNull);
    final y = await repo.statistics(2026);
    expect(y.count, 5);
    expect(y.monthly.take(2), [4, 1]);
    expect((await repo.statistics(2025)).count, 0);
  });
  test('回收站只计一次，批量清理仅删除所选应用私有原件，保留相册源文件', () async {
    final id = await save(DateTime(2026));
    final a = await attach(id, Capture.gallery, 8);
    final b = await attach(id, Capture.video, 22);
    final c = await attach(id, Capture.voice, 51);
    await repo.setRemoved(id, a.id, true);
    await repo.setRemoved(id, b.id, true);
    final trashed = await save(DateTime(2025));
    final d = await attach(trashed, Capture.video, 33);
    await repo.setRemoved(trashed, d.id, true);
    await repo.setTrashed(trashed, true);
    final status = await repo.storageReport();
    expect(status.originals, 114);
    expect(status.bytes(StorageGroup.active), 51);
    expect(status.bytes(StorageGroup.removed), 30);
    expect(status.bytes(StorageGroup.trash), 33);
    expect(status.reclaimable, 63);
    expect(status.trashedEntries, 1);
    expect(status.databaseBytes, greaterThan(0));
    final active = await repo.storedItems(StorageGroup.active);
    await expectLater(repo.purgeSelection(active), throwsStateError);
    final removed = await repo.storedItems(StorageGroup.removed);
    expect(removed.first.id, b.id);
    await repo.purgeSelection(removed);
    expect(await a.file.exists(), isFalse);
    expect(await b.file.exists(), isFalse);
    expect(await c.file.exists(), isTrue);
    expect(await d.file.exists(), isTrue);
    await repo.purgeSelection(await repo.storedItems(StorageGroup.trash));
    expect(await d.file.exists(), isFalse);
    expect(await original.exists(), isTrue);
    expect((await repo.storageReport()).reclaimable, 0);
    expect(await repo.list(trash: true), isEmpty);
  });
  test('已恢复的附件和记录不会被旧选择误删，批量失败全部回滚', () async {
    final id = await save(DateTime(2026));
    final a = await attach(id, Capture.gallery, 8);
    final b = await attach(id, Capture.video, 14);
    await repo.setRemoved(id, a.id, true);
    await repo.setRemoved(id, b.id, true);
    final old = await repo.storedItems(StorageGroup.removed);
    await repo.setRemoved(id, a.id, false);
    await expectLater(repo.purgeSelection(old), throwsStateError);
    expect((await repo.attachments(id)).length, 2);
    await repo.setTrashed(id, true);
    final trash = await repo.storedItems(StorageGroup.trash);
    await repo.setTrashed(id, false);
    await expectLater(repo.purgeSelection(trash), throwsStateError);
    expect(await b.file.exists(), isTrue);
    expect((await repo.attachments(id)).length, 2);
  });
  test('今天收起只保存本地日期，次日重新展示', () async {
    final today = DateTime(2026, 12, 31);
    expect(await repo.inspirationHidden(today), isFalse);
    await repo.hideInspiration(today);
    expect(await repo.inspirationHidden(today), isTrue);
    expect(await repo.inspirationHidden(DateTime(2027)), isFalse);
    await repo.hideInspiration(null);
    expect(await repo.inspirationHidden(today), isFalse);
  });
}
