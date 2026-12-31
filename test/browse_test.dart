import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/data/journal.dart';
import 'package:life_director/main.dart';
import 'package:life_director/style.dart';

void main() {
  final schema = File('docs/schema-v1.sql').readAsStringSync();
  late EntryRepository repo;
  late DateTime now;
  setUp(() {
    repo = EntryRepository(JournalDatabase(NativeDatabase.memory(), schema));
    now = DateTime(2026, 10, 18, 18, 59, 59);
  });
  tearDown(() => repo.close());
  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(350, 740);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      LifeDirectorApp(repository: repo, clock: () => now),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  test('07 点、19 点与午夜切换边界', () {
    expect(isNight(DateTime(2026, 12, 31, 6, 59)), isTrue);
    expect(isNight(DateTime(2026, 12, 31, 7)), isFalse);
    expect(isNight(DateTime(2026, 12, 31, 19)), isTrue);
    expect(nextBoundary(DateTime(2026, 12, 31, 23)), DateTime(2027));
  });
  test('原时区日期与手机日期不同，跨月周历、日筛选及回收站一致', () async {
    final id = await repo.save(
      Note(
        '本地已跨年',
        '',
        DateTime.utc(2026, 12, 31, 17).millisecondsSinceEpoch,
        480,
      ),
    );
    final dec = await repo.save(
      Note(
        '本地还没跨年',
        '',
        DateTime.utc(2027, 1, 1, 2).millisecondsSinceEpoch,
        -300,
      ),
    );
    final jan = DateTime.utc(2027, 1, 1);
    final days = await repo.monthDays(jan);
    expect(days[jan.millisecondsSinceEpoch]?.count, 1);
    expect(days[DateTime.utc(2026, 12, 31).millisecondsSinceEpoch]?.count, 1);
    expect((await repo.list(day: jan)).single.id, id);
    await repo.setTrashed(id, true);
    expect(await repo.list(day: jan), isEmpty);
    expect(
      (await repo.monthDays(jan)).containsKey(jan.millisecondsSinceEpoch),
      isFalse,
    );
    expect((await repo.memories(9)).frames.single.id, dec);
  });
  test('回忆窗口只加载五条并且随机定位可超过第一页', () async {
    for (int i = 0; i < 55; i++) {
      await repo.save(Note.at(now.subtract(Duration(days: i)), title: '记录 $i'));
    }
    final win = await repo.memories(47);
    expect(win.total, 55);
    expect(win.frames.length, 5);
    expect(win.frames[win.index - win.start].note.title, '记录 47');
    expect((await repo.memories(90)).index, 54);
  });
  testWidgets('前台自动换肤及恢复前台后重算，保留编辑内容', (tester) async {
    await launch(tester);
    Color accent() => Theme.of(
      tester.element(find.byType(Scaffold).last),
    ).colorScheme.primary;
    expect(accent(), const Color(0xffb54322));
    await tap(tester, find.text('记录'));
    await tap(tester, find.text('文字'));
    await tester.enterText(find.byType(TextField).last, '写到一半');
    now = DateTime(2026, 10, 18, 19);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(accent(), const Color(0xffc3a6ff));
    expect(find.text('写到一半'), findsOneWidget);
    now = DateTime(2026, 10, 19, 9);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(accent(), const Color(0xffb54322));
    expect(find.text('写到一半'), findsOneWidget);
  });
  testWidgets('周历、月历翻页、照片墙及返回全部记录', (tester) async {
    await repo.save(Note.at(now, title: '江边的船'));
    await repo.save(Note.at(DateTime(2026, 10, 17), title: '游戏通关'));
    await launch(tester);
    await tap(tester, find.text('17'));
    expect(find.text('游戏通关'), findsOneWidget);
    expect(find.text('江边的船'), findsNothing);
    await tap(tester, find.text('10 月 17 日'));
    await tap(tester, find.byTooltip('上个月'));
    expect(find.text('2026 年 9 月'), findsOneWidget);
    await tap(tester, find.byTooltip('下个月'));
    await tap(tester, find.text('18'));
    expect(find.text('江边的船'), findsOneWidget);
    await tap(tester, find.text('照片墙'));
    expect(find.text('这个月还没有照片'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('全部日期'));
    expect(find.text('游戏通关'), findsOneWidget);
  });
  testWidgets('放映厅缩略图按窗口定位，跳过私密手记', (tester) async {
    for (var day = 11; day <= 18; day++) {
      final id = await repo.save(
        Note.at(DateTime(2026, 10, day), title: '第 $day 天'),
      );
      if (day == 16) await repo.mark(id, private: true);
    }
    await launch(tester);
    await tap(tester, find.text('回忆'));
    expect(find.text('10/16'), findsNothing);
    expect(find.text('10/11'), findsNothing);
    await tap(tester, find.text('10/13'));
    expect(find.text('第 13 天'), findsOneWidget);
    await tap(tester, find.text('10/11'));
    expect(find.text('第 11 天'), findsOneWidget);
    await tap(tester, find.byTooltip('下一段回忆'));
    expect(find.text('第 18 天'), findsOneWidget);
  });

  testWidgets('小屏大字号下手记和回忆仍可切换', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await repo.save(Note.at(now, title: '长标题用来检查窄屏时手记的换行', body: '一段普通的正文'));
    await repo.save(Note.at(DateTime(2026, 10, 17), title: '海边'));
    await tester.pumpWidget(
      LifeDirectorApp(repository: repo, clock: () => now),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('回忆'));
    await tap(tester, find.text('10/17'));
    expect(find.text('海边'), findsOneWidget);
    await tap(tester, find.text('故事'));
    expect(find.text('时光胶囊'), findsOneWidget);
    await tap(tester, find.text('手记'));
    await tap(tester, find.text('记录'));
    expect(find.text('导入视频'), findsOneWidget);
  });

  testWidgets('回忆切换、随机回忆、打开详情与返回手记', (tester) async {
    await repo.save(Note.at(now, title: '今天的事'));
    await repo.save(Note.at(DateTime(2026, 10, 17), title: '昨天的事'));
    await launch(tester);
    await tap(tester, find.text('回忆'));
    expect(find.text('今天的事'), findsOneWidget);
    await tap(tester, find.byTooltip('下一段回忆'));
    expect(find.text('昨天的事'), findsOneWidget);
    await tap(tester, find.text('随机回忆'));
    expect(find.text('今天的事'), findsOneWidget);
    await tester.fling(find.text('今天的事'), const Offset(-150, 0), 700);
    await tester.pumpAndSettle();
    expect(find.text('昨天的事'), findsOneWidget);
    await tap(tester, find.text('查看记录'));
    expect(find.text('追加素材'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('手记'));
    expect(find.text('生活时间线'), findsOneWidget);
  });
}
