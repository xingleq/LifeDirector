import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/main.dart';

void main() {
  final schema = File('docs/schema-v1.sql').readAsStringSync();
  late JournalDatabase db;
  late EntryRepository repository;

  setUp(() {
    db = JournalDatabase(NativeDatabase.memory(), schema);
    repository = EntryRepository(db);
  });
  tearDown(() => db.close());

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(LifeDirectorApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('生活时间线'), findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('在详情新建分类、添加标签，再筛选时间线', (tester) async {
    await repository.save(Note.at(DateTime.now(), title: '游戏记录'));
    await repository.save(Note.at(DateTime.now(), title: '其他记录'));
    await launch(tester);
    await tester.ensureVisible(find.text('游戏记录'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('游戏记录'));
    await tap(tester, find.text('分类与标签'));
    await tap(tester, find.text('新建分类'));
    await tester.enterText(find.byType(TextFormField), '休闲');
    await tap(tester, find.text('新建'));
    await tap(tester, find.text('新建标签'));
    await tester.enterText(find.byType(TextFormField), '通关');
    await tap(tester, find.text('新建'));
    await tap(tester, find.text('保存分类与标签'));
    expect(find.text('休闲  #通关'), findsOneWidget);
    await tap(tester, find.byTooltip('分类与标签'));
    await tap(tester, find.text('通关'));
    await tap(tester, find.text('应用筛选'));
    expect(find.text('其他记录'), findsNothing);
    await tap(tester, find.byTooltip('清除筛选'));
    expect(find.text('其他记录'), findsOneWidget);
  });

  testWidgets('启动后直接显示中文时间线，草稿不进时间线且可继续', (tester) async {
    await launch(tester);
    expect(find.text('还没有记录'), findsOneWidget);
    expect(
      Localizations.localeOf(tester.element(find.byType(Scaffold))),
      const Locale('zh', 'CN'),
    );
    await tap(tester, find.text('记录'));
    expect(find.text('拍照'), findsOneWidget);
    expect(find.text('相册'), findsOneWidget);
    expect(find.text('录音'), findsOneWidget);
    expect(find.text('录像'), findsOneWidget);
    expect(find.text('导入视频'), findsOneWidget);
    await tap(tester, find.text('文字'));
    final done = find.widgetWithText(FilledButton, '完成');
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, '练琴 15 分钟');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('草稿已保存到本机'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('还没有记录'), findsOneWidget);
    await tap(tester, find.text('记录 · 有草稿'));
    await tap(tester, find.text('继续草稿'));
    expect(find.text('练琴 15 分钟'), findsOneWidget);
    await tap(tester, done);
    expect(find.text('练琴 15 分钟'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('继续草稿'), findsNothing);
  });

  testWidgets('保存、查看全文、编辑、删除、回收站恢复', (tester) async {
    await launch(tester);
    await tap(tester, find.text('记录'));
    await tap(tester, find.text('文字'));
    await tester.enterText(find.byType(TextField).first, '游戏通关');
    await tester.enterText(find.byType(TextField).last, '今天看到了结局');
    await tester.pump();
    await tap(tester, find.text('完成'));
    await tap(tester, find.text('游戏通关'));
    await tap(tester, find.text('追加素材'));
    expect(find.text('相册'), findsOneWidget);
    expect(find.text('录音'), findsOneWidget);
    expect(find.text('拍照'), findsOneWidget);
    expect(find.text('文字'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('游戏通关'));
    await tap(tester, find.text('编辑'));
    await tester.enterText(find.byType(TextField).last, '解锁隐藏结局');
    await tester.pump();
    await tap(tester, find.text('完成'));
    expect(find.text('今天看到了结局'), findsNothing);
    await tap(tester, find.text('解锁隐藏结局'));
    await tap(tester, find.byTooltip('移入回收站'));
    expect(find.text('还没有记录'), findsOneWidget);
    await tap(tester, find.byTooltip('更多'));
    await tap(tester, find.text('回收站'));
    await tap(tester, find.text('游戏通关'));
    await tap(tester, find.text('恢复'));
    expect(find.text('回收站是空的'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('解锁隐藏结局'), findsOneWidget);
  });

  testWidgets('退出编辑后保留原文，继续编辑并放弃草稿', (tester) async {
    final id = await repository.save(Note.at(DateTime.now(), body: '原文'));
    await launch(tester);
    await tap(tester, find.text('原文'));
    await tap(tester, find.text('编辑'));
    await tester.enterText(find.byType(TextField).last, '还没写完');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('有草稿'), findsOneWidget);
    await tap(tester, find.text('原文'));
    await tap(tester, find.text('继续编辑'));
    expect(find.text('还没写完'), findsOneWidget);
    await tap(tester, find.byTooltip('放弃草稿'));
    await tap(tester, find.text('放弃'));
    expect(find.text('原文'), findsOneWidget);
    expect(await repository.draft(id), isNull);
  });

  testWidgets('按发生日分组，搜索正文后退出可见全部记录', (tester) async {
    final past = DateTime.now().subtract(const Duration(days: 4));
    await repository.save(Note.at(past, body: '电影散场'));
    await repository.save(Note.at(past, body: '游戏截图'));
    await launch(tester);
    expect(
      find.text('${past.year}年${past.month}月${past.day}日'),
      findsOneWidget,
    );
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), '散场');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('游戏截图'), findsNothing);
    expect(find.text('电影散场'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    expect(find.text('游戏截图'), findsOneWidget);
  });
}
