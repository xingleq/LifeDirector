import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const picker = MethodChannel('app.lifedirector.mobile/backup');
  const storage = MethodChannel('app.lifedirector.mobile/storage');
  final bridge = Platform.environment['LD_TEST_VAULT'];
  late Directory dir, libraries;
  late EntryRepository repo;
  bool failVerify = false;
  bool corrupt = false;
  const password = '测试密码-test-1234';
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('life-backup-');
    libraries = Directory(p.join(dir.path, 'libraries'));
    repo = EntryRepository(
      await JournalDatabase.open(file: await activeFile(libraries)),
    );
    messenger.setMockMethodCallHandler(picker, (_) async => 'content://test');
    messenger.setMockMethodCallHandler(storage, (call) async {
      final args = call.arguments as Map;
      final folder = args['folder'] as String;
      if (call.method == 'verify' && failVerify) {
        throw PlatformException(code: 'failed');
      }
      if (bridge != null) {
        final result = await Process.run(
          bridge,
          ['-test.run=^TestFlutterBridge\$'],
          environment: {
            'LD_TEST_BRIDGE': '1',
            'LD_TEST_DIR': folder,
            'LD_TEST_ARCHIVE': p.join(dir.path, 'backup.tar.age'),
            'LD_TEST_PASSWORD': args['password'],
            'LD_TEST_ROOT': args['root'] ?? '',
            'LD_TEST_OP': call.method,
          },
        );
        if (result.exitCode != 0) {
          throw PlatformException(code: 'failed', message: result.stdout);
        }
      } else {
        // Plain test fixture only. Set LD_TEST_VAULT for real age + tar.
        if (args['password'] != password) {
          throw PlatformException(code: 'wrong');
        }
        if (call.method == 'verify') return null;
        final writing = call.method == 'write';
        final from = writing ? folder : dir.path;
        final to = writing ? dir.path : folder;
        for (final name in ['life.db', 'manifest.json']) {
          await File(p.join(from, name)).copy(p.join(to, name));
        }
        await Directory(p.join(to, 'media')).create();
        await for (final f in Directory(
          p.join(writing ? args['root'] : from, 'media'),
        ).list()) {
          await File(f.path).copy(p.join(to, 'media', p.basename(f.path)));
        }
      }
      if (corrupt && call.method == 'read') {
        await File(p.join(folder, 'manifest.json')).writeAsString('{}');
      }
      return null;
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(picker, null);
    messenger.setMockMethodCallHandler(storage, null);
    await repo.close();
    await dir.delete(recursive: true);
  });
  test('V3 加密备份恢复胶囊独立原件、未拆状态和故事关系', () async {
    final entry = await repo.save(Note.at(DateTime(2024), title: '三月'));
    final story = await repo.saveStory(StoryKind.chapter, '旅途');
    await repo.addEntries(story, [entry]);
    final id = await repo.writeLetter('我', '新年好', DateTime(2026));
    final op = await repo.beginCapture(Capture.voice, capsuleId: id);
    await op.recording.writeAsBytes([7, 9, 12]);
    await op.select([op.recording]);
    await repo.commitCapture(
      op,
      inspect: (_, _) async => (duration: 1000, taken: null),
    );
    await repo.sealLetter(id, DateTime(2024));
    final info = await repo.exportBackup(password);
    expect(info!.files, 1);
    await repo.openLetter(id, DateTime(2026));
    await repo.deleteStory(story);
    expect((await repo.backupStatus()).changes['capsule.upsert'], 1);
    expect(await repo.restoreBackup(password, (_) async => true), true);
    expect((await repo.storyDetail(story)).entries.single.id, entry);
    await expectLater(repo.letterContent(id), throwsStateError);
    await repo.openLetter(id, DateTime(2026));
    expect(
      await (await repo.letterContent(id)).media.single.file.readAsBytes(),
      [7, 9, 12],
    );
    expect((await repo.checkLibrary()).damaged, 0);
  });
  test('V3 加密快照保留私密标记、心情和独立录音信息', () async {
    final id = await repo.save(Note.at(DateTime(2025), title: '旧时的雨'));
    final capture = await repo.beginCapture(Capture.voice, entryId: id);
    await capture.recording.writeAsBytes([12, 45, 67]);
    await capture.select([capture.recording]);
    await repo.commitCapture(
      capture,
      inspect: (_, _) async => (duration: 3200, taken: null),
    );
    final audio = (await repo.sounds()).single.media;
    await repo.renameSound(
      audio.id,
      title: '雨声',
      category: '自然',
      favorite: true,
    );
    await repo.mark(
      id,
      favorite: true,
      firstTime: true,
      private: true,
      traits: const Traits([Mood.calm], ['慢下来']),
    );
    final info = await repo.exportBackup(password);
    expect(info!.manifest['schema'], 3);
    await repo.mark(id, private: false);
    expect((await repo.backupStatus()).changes['entry.upsert'], 1);
    expect(await repo.restoreBackup(password, (_) async => true), true);
    expect(await repo.sounds(), isEmpty);
    expect(await repo.list(), isEmpty);
    final entry = (await repo.list(collection: Collection.private)).single;
    expect(entry.favorite && entry.firstTime, true);
    expect(entry.traits.description, '平静 · 慢下来');
    expect(entry.media.single.audioTitle, '雨声');
    expect(entry.media.single.audioFavorite, true);
  });
  test('主库无法打开时可在独立目录恢复，失败取消均不改原库', () async {
    await repo.save(Note.at(DateTime(2026), title: '备份中的手记'));
    await Directory(p.join(libraries.path, 'main', 'media')).create();
    await repo.exportBackup(password);
    await repo.save(Note.at(DateTime(2026, 2), title: '之后追加'));
    await repo.close();
    final marker = File(p.join(dir.path, 'active'));
    await marker.writeAsString('broken');
    await expectLater(
      recoverBackup(libraries, 'wrong', (_) async => true),
      throwsA(isA<PlatformException>()),
    );
    expect(
      await recoverBackup(libraries, password, (_) async => false),
      isFalse,
    );
    expect(await marker.readAsString(), 'broken');
    expect(await libraries.list().length, 1);
    expect(
      await recoverBackup(libraries, password, (info) async => info.count == 1),
      isTrue,
    );
    repo = EntryRepository(
      await JournalDatabase.open(
        file: await activeFile(libraries, clean: true),
      ),
    );
    expect((await repo.list()).single.note.title, '备份中的手记');
    expect((await repo.otherLibraries()).single.count, 2);
    await repo.openOtherLibrary('main');
    expect((await repo.list()).first.note.title, '之后追加');
  });

  test(
    '全库快照、失败不更新、取消不覆盖、恢复、重启、切回和清理（${bridge == null ? "测试文件" : "真实 age"}）',
    () async {
      final note = Note.at(DateTime.now(), body: '私人记录');
      final id = await repo.save(note);
      final tag = await repo.saveLabel(LabelKind.tag, '保留');
      await repo.organize(id, LabelFilter(tags: [tag]));
      final op = await repo.beginCapture(Capture.videoGallery, entryId: id);
      final clip = await File(
        p.join(dir.path, 'test.mp4'),
      ).writeAsBytes([8, 3, 1]);
      await op.select([clip]);
      await repo.commitCapture(
        op,
        inspect: (_, _) async => (duration: 1000, taken: null),
      );
      final asset = (await repo.attachments(id)).single;
      await repo.setRemoved(id, asset.id, true);
      await repo.setTrashed(id, true);
      await repo.writeDraft(null, note);
      failVerify = true;
      await expectLater(
        repo.exportBackup(password),
        throwsA(isA<PlatformException>()),
      );
      expect((await repo.backupStatus()).last, isNull);
      failVerify = false;
      final info = await repo.exportBackup(password);
      if (bridge != null) {
        final encrypted = await File(
          p.join(dir.path, 'backup.tar.age'),
        ).readAsBytes();
        expect(
          String.fromCharCodes(encrypted.take(21)),
          startsWith('age-encryption.org/v1'),
        );
      }
      expect(info!.files, 1);
      expect(info.count, 1);
      expect((await repo.backupStatus()).changes, isEmpty);
      expect((await repo.backupStatus()).draftsChanged, isFalse);
      await repo.writeDraft(null, Note.at(DateTime(2026), body: '更新草稿'));
      expect((await repo.backupStatus()).draftsChanged, isTrue);
      await repo.writeDraft(null, note);
      expect((await repo.backupStatus()).draftsChanged, isFalse);
      await repo.purge(id);
      expect((await repo.backupStatus()).changes['entry.purge'], 1);
      await repo.writeDraft(null, null);
      expect((await repo.backupStatus()).draftsChanged, isTrue);
      await expectLater(
        repo.restoreBackup('wrong', (_) async => true),
        throwsA(isA<PlatformException>()),
      );
      expect(await repo.restoreBackup(password, (_) async => false), isFalse);
      corrupt = true;
      await expectLater(
        repo.restoreBackup(password, (_) async => true),
        throwsA(anything),
      );
      corrupt = false;
      expect(await repo.list(trash: true), isEmpty);
      expect(
        await repo.restoreBackup(
          password,
          (preview) async => preview.count == 1,
        ),
        isTrue,
      );
      await repo.close();
      repo = EntryRepository(
        await JournalDatabase.open(
          file: await activeFile(libraries, clean: true),
        ),
      );
      expect((await repo.list(trash: true)).single.tags.single, tag);
      expect((await repo.draft(null))!.body, note.body);
      final restored = (await repo.attachments(id)).single;
      expect(restored.removed, isTrue);
      expect(await restored.file.readAsBytes(), [8, 3, 1]);
      expect((await repo.backupStatus()).last, isNull);
      await repo.previousLibrary(remove: false);
      expect(await repo.list(trash: true), isEmpty);
      await repo.previousLibrary(remove: false);
      await repo.previousLibrary(remove: true);
      expect((await repo.backupStatus()).hasPrevious, isFalse);
      expect(await restored.file.exists(), isTrue);
    },
  );
}
