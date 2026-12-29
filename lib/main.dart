import 'dart:async';
import 'package:flutter/material.dart';
import 'style.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/journal.dart';
import 'timeline/timeline_page.dart';

void main() => runApp(const LifeDirectorApp());

class LifeDirectorApp extends StatefulWidget {
  const LifeDirectorApp({
    super.key,
    this.repository,
    this.clock = DateTime.now,
  });
  final EntryRepository? repository;
  final DateTime Function() clock;
  @override
  State<LifeDirectorApp> createState() => _LifeDirectorAppState();
}

class _LifeDirectorAppState extends State<LifeDirectorApp>
    with WidgetsBindingObserver {
  late DateTime _now;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reschedule();
  }

  void _reschedule() {
    _timer?.cancel();
    _now = widget.clock();
    _timer = Timer(nextBoundary(_now).difference(_now), _refresh);
  }

  void _refresh() {
    if (mounted) setState(_reschedule);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    return JournalDay(
      DateUtils.dateOnly(_now),
      child: MaterialApp(
        title: 'Life Director',
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: journalTheme(isNight(_now)),
        home: repository == null
            ? const _OpenJournal()
            : TimelinePage(repository),
      ),
    );
  }
}

class _OpenJournal extends StatefulWidget {
  const _OpenJournal();

  @override
  State<_OpenJournal> createState() => _OpenJournalState();
}

class _OpenJournalState extends State<_OpenJournal> {
  Future<EntryRepository> _open() async =>
      EntryRepository(await JournalDatabase.open());
  late Future<EntryRepository> _database = _open();

  @override
  void dispose() {
    _database.then((db) => db.close(), onError: (Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _database,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return TimelinePage(snapshot.requireData);
      }
      return Scaffold(
        body: Center(
          child: snapshot.hasError
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('无法打开本地记录，请检查设备存储空间'),
                    TextButton(
                      onPressed: () => setState(() => _database = _open()),
                      child: const Text('重新打开'),
                    ),
                  ],
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}
