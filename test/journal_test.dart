import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File file;
  late JournalDatabase db;
  late EntryRepository repo;
  final note = Note.at(DateTime.utc(2026, 12, 25), body: '口琴练习');

  Future<void> open() async {
    db = await JournalDatabase.open(file: file);
    repo = EntryRepository(db);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('life-director-');
    file = File('${dir.path}/life.db');
    await open();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<Object?> scalar(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.single;

  test('写入、关闭文件、重新打开后库身份、记录、草稿和版本不丢失', () async {
    final library = await scalar('SELECT library_id FROM library_info');
    final id = await repo.save(note);
    await repo.writeDraft(id, Note.at(DateTime.now(), title: '未完成'));
    await repo.writeDraft(null, note);
    final version = await scalar('SELECT max(revision) FROM local_changes');
    await db.close();
    await open();
    expect(await scalar('SELECT library_id FROM library_info'), library);
    expect(await scalar('PRAGMA foreign_keys'), 1);
    expect((await repo.list()).single.id, id);
    expect((await repo.list()).single.hasDraft, isTrue);
    expect((await repo.draft(id))!.title, '未完成');
    expect((await repo.draft(null))!.body, note.body);
    await repo.save(Note.at(DateTime.now(), body: '第二次练习'), id: id);
    expect(await repo.draft(id), isNull);
    expect(
      await scalar('SELECT max(revision) FROM local_changes'),
      greaterThan(version as int),
    );
    expect(await scalar('PRAGMA integrity_check'), 'ok');
  });

  test('保存事务失败时保留草稿和原文，重试后保持原始时间及顺序', () async {
    final id = await repo.save(note);
    await repo.save(Note.at(DateTime.utc(2026, 12, 26), body: '新记录'));
    final edited = Note('补充', '复习长音', note.occurredAt, note.offsetMinutes);
    await repo.writeDraft(id, edited);
    final prior = await scalar('SELECT max(revision) FROM local_changes');
    await db.customStatement('''
      CREATE TRIGGER interrupt_save BEFORE DELETE ON text_drafts
      BEGIN SELECT RAISE(ABORT, 'simulated failure'); END;
    ''');
    await expectLater(repo.save(edited, id: id), throwsA(isA<Exception>()));
    expect((await repo.list()).last.note.body, note.body);
    expect((await repo.draft(id))!.body, edited.body);
    expect(await scalar('SELECT max(revision) FROM local_changes'), prior);
    await db.customStatement('DROP TRIGGER interrupt_save');
    await repo.save(edited, id: id);
    final last = (await repo.list()).last;
    expect(last.note.occurredAt, note.occurredAt);
    expect(last.note.body, edited.body);
    expect(last.hasDraft, isFalse);
  });

  test('原始时区跨日、同一时刻分页、中文和特殊字符按字面匹配', () async {
    final other = Note('周末', '100%_完成', note.occurredAt, -480);
    expect(other.wallTime.day, 24);
    await repo.save(other);
    await repo.save(note);
    final first = (await repo.list(limit: 1)).single;
    final second = (await repo.list(after: first)).single;
    expect(first.id, isNot(second.id));
    expect((await repo.list(query: '口琴')).single.note.body, note.body);
    expect((await repo.list(query: '%_')).single.note.title, '周末');
    expect(await repo.list(query: "' OR 1=1 --"), isEmpty);
    await expectLater(
      repo.save(Note.at(DateTime.now(), body: '  ')),
      throwsArgumentError,
    );
  });

  test('删除可恢复，拒绝直接清除及修改回收站内容，永久清除保留变更标记', () async {
    final id = await repo.save(note);
    await repo.writeDraft(id, note);
    await expectLater(repo.purge(id), throwsStateError);
    await repo.setTrashed(id, true);
    expect(await repo.list(), isEmpty);
    await expectLater(repo.save(note, id: id), throwsStateError);
    expect(await repo.draft(id), isNotNull);
    expect((await repo.list(trash: true)).single.id, id);
    await repo.setTrashed(id, false);
    expect((await repo.list()).single.id, id);
    await repo.setTrashed(id, true);
    await repo.purge(id);
    expect(await repo.draft(id), isNull);
    expect(await scalar('SELECT operation FROM local_changes'), 'purge');
  });
}
