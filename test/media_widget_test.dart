import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/main.dart';
import 'package:life_director/timeline/media_widgets.dart';
import 'package:life_director/timeline/timeline_widgets.dart';

class _PreviewRepository extends EntryRepository {
  _PreviewRepository(this.db, this.photo) : super(db);

  final JournalDatabase db;
  final File photo;

  @override
  Future<List<Entry>> list({
    bool trash = false,
    Collection? collection,
    String query = '',
    LabelFilter filter = const LabelFilter(),
    DateTime? day,
    DateTime? from,
    DateTime? through,
    Entry? after,
    int limit = 40,
  }) async {
    final row = await db
        .customSelect('SELECT *, 0 AS has_draft FROM entries')
        .getSingle();
    return [
      Entry.fromRow(row, [
        MediaItem('photo', photo, false, null),
        MediaItem('recording', File('test.m4a'), true, 73000),
        MediaItem('video', File('test.mp4'), false, 38000, video: true),
        MediaItem('photo2', photo, false, null),
      ]),
    ];
  }
}

void main() {
  testWidgets('窄屏下混合记录显示照片、录音时长，点开详情能够查看大图和追加', (tester) async {
    tester.view.physicalSize = const Size(340, 670);
    tester.view.devicePixelRatio = 1;
    final db = JournalDatabase(
      NativeDatabase.memory(),
      File('docs/schema-v1.sql').readAsStringSync(),
    );
    addTearDown(db.close);
    final repo = _PreviewRepository(
      db,
      File('android/app/src/main/res/mipmap-hdpi/ic_launcher.png'),
    );
    await repo.save(Note.at(DateTime.now(), title: '练习记录'));
    await tester.pumpWidget(LifeDirectorApp(repository: repo));
    await tester.pumpAndSettle();
    final previews = find.descendant(
      of: find.byType(TimelineCard),
      matching: find.byType(Cover),
    );
    expect(previews, findsNWidgets(3));
    expect(
      tester.getSize(previews.first).width,
      greaterThan(tester.getSize(previews.last).width),
    );
    expect(find.text('1 段录音 · 01:13'), findsOneWidget);
    expect(find.text('2 张照片  ·  1 段视频 · 00:38'), findsOneWidget);
    await tester.tap(find.text('练习记录'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放录音'), findsOneWidget);
    expect(find.text('管理附件'), findsOneWidget);
    expect(find.text('播放视频'), findsOneWidget);
    expect(find.text('追加素材'), findsOneWidget);
    await tester.tap(find.byType(Image).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-310, 0), 800);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });
}
