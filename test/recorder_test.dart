import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_director/timeline/recorder.dart';

void main() {
  late List<String> calls;
  late bool allowed;
  late File? saved;

  Future<void> launch(WidgetTester tester) async {
    saved = null;
    calls = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('com.llfbandit.record/messages');
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'create') {
        final id = call.arguments['recorderId'];
        messenger.setMockMethodCallHandler(
          MethodChannel('com.llfbandit.record/events/$id'),
          (_) async => null,
        );
      }
      if (call.method == 'hasPermission') return allowed;
      if (call.method == 'isRecording') return false;
      if (call.method == 'start') expect(call.arguments['path'], 'take.m4a');
      if (call.method == 'stop') return 'take.m4a';
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await recordVoice(context, File('take.m4a'));
              },
              child: const Text('录音'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('录音'));
    await tester.pumpAndSettle();
  }

  testWidgets('拒绝权限时不启动录音，只提示并关闭', (tester) async {
    allowed = false;
    await launch(tester);
    expect(find.textContaining('未获得麦克风权限'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('start')));
    expect(saved, isNull);
  });

  testWidgets('录音可以暂停、继续并保存，停止只执行一次', (tester) async {
    allowed = true;
    await launch(tester);
    expect(find.text('正在录音'), findsOneWidget);
    await tester.tap(find.byTooltip('暂停录音'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停'), findsOneWidget);
    await tester.tap(find.byTooltip('继续录音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('结束并保存'));
    await tester.pumpAndSettle();
    // EventChannel subscriptions finish cancellation outside the widget clock.
    for (var i = 0; i < 5 && !calls.contains('dispose'); i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect(
      calls,
      containsAllInOrder(['start', 'pause', 'resume', 'stop', 'dispose']),
    );
    expect(calls.where((e) => e == 'stop').length, 1);
    expect(saved?.path, 'take.m4a');
  });

  testWidgets('取消录音不返回文件', (tester) async {
    allowed = true;
    await launch(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, contains('cancel'));
    expect(saved, isNull);
  });
}
