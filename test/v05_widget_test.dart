import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/main.dart';
import 'package:life_director/timeline/capture.dart';
import 'package:life_director/timeline/inspiration.dart';

void main() {
  late EntryRepository repo;
  final now = DateTime(2026, 10, 18, 10);
  setUp(() {
    repo = EntryRepository(
      JournalDatabase(
        NativeDatabase.memory(),
        File('docs/schema-v1.sql').readAsStringSync(),
      ),
    );
  });
  tearDown(() => repo.close());
  Future<void> launch(WidgetTester t) async {
    t.view.physicalSize = const Size(340, 740);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(LifeDirectorApp(repository: repo, clock: () => now));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  test('每天的灵感固定，前三次覆盖三种记录方式，二十四句不重复', () {
    final prompts = List.generate(24, (i) => promptFor(now, i));
    expect(prompts.map((p) => p.text).toSet(), hasLength(24));
    expect(prompts.take(3).map((p) => p.source).toSet(), {
      Source.camera,
      Source.video,
      Source.voice,
    });
    expect(promptFor(now.add(const Duration(hours: 4)), 0), prompts.first);
  });
  testWidgets('首页更换、收起和重新显示灵感，不会生成空记录', (t) async {
    await launch(t);
    expect(find.text('今日灵感'), findsOneWidget);
    for (int i = 0; i < 3; i++) {
      final prompt = promptFor(now, i);
      expect(find.text(prompt.text), findsOneWidget);
      expect(find.text(prompt.action), findsOneWidget);
      await tap(t, find.text('换一句'));
    }
    await tap(t, find.byTooltip('今天收起'));
    expect(find.text('今日灵感'), findsNothing);
    await tap(t, find.byTooltip('更多'));
    await tap(t, find.text('显示今日灵感'));
    expect(find.text('今日灵感'), findsOneWidget);
    expect(await repo.list(), isEmpty);
  });
  testWidgets('那年今日打开记录详情，年度下钻到月份与当天', (t) async {
    await repo.save(Note.at(now, title: '今天的照片'));
    await repo.save(Note.at(DateTime(2025, 10, 18), title: '一年前的我'));
    await launch(t);
    await tap(t, find.text('那年今日'));
    expect(find.text('一年前的我'), findsOneWidget);
    expect(find.text('今天的照片'), findsNothing);
    await tap(t, find.text('一年前的我'));
    expect(find.text('追加素材'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('记录统计'));
    expect(find.text('每日手记'), findsOneWidget);
    await tap(t, find.text('年度'));
    await tap(t, find.text('10月 · 1 条'));
    await tap(t, find.text('18'));
    expect(find.text('全部日期'), findsOneWidget);
    expect(find.text('今天的照片'), findsOneWidget);
    expect(find.text('今日灵感'), findsNothing);
    expect(find.text('一年前的我'), findsNothing);
  });
  testWidgets('存储管理展示纯文字回收站，取消批量清理保留内容并可恢复', (t) async {
    final id = await repo.save(Note.at(now, title: '保留我'));
    await repo.setTrashed(id, true);
    await launch(t);
    await tap(t, find.byTooltip('更多'));
    await tap(t, find.text('存储空间'));
    await t.ensureVisible(find.text('回收站'));
    await tap(t, find.text('回收站'));
    await tap(t, find.byType(Checkbox));
    await tap(t, find.textContaining('永久清理 1 项'));
    await tap(t, find.text('取消'));
    expect(await repo.list(trash: true), hasLength(1));
    await tap(t, find.text('恢复'));
    expect((await repo.list()).single.id, id);
  });
}
