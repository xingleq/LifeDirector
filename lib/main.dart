import 'dart:async';
import 'package:flutter/material.dart';
import 'style.dart';
import 'opening.dart';
import 'preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/journal.dart';
import 'timeline/backup_page.dart';
import 'timeline/media_widgets.dart';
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
  final _prefs = JournalPreferences();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefs.load();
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
  void didHaveMemoryPressure() {
    VideoFrames.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _prefs.background();
    }
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _prefs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    return PreferencesScope(
      notifier: _prefs,
      child: ListenableBuilder(
        listenable: _prefs,
        builder: (_, _) => JournalDay(
          DateUtils.dateOnly(_now),
          child: MaterialApp(
            title: 'Life Director',
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: journalTheme(_prefs.night(_now)),
            builder: (_, child) => JournalGate(child: child!),
            home: repository == null
                ? const _OpenJournal()
                : TimelinePage(repository),
          ),
        ),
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
  bool _brand = true;
  Future<EntryRepository> _open() async {
    final prefs = PreferencesScope.of(context)!;
    final image = precacheImage(
      AssetImage('assets/brand/${prefs.welcomed ? "launch" : "welcome"}.png'),
      context,
      onError: (_, _) {},
    );
    final repo = EntryRepository(await JournalDatabase.open());
    // Do not start the short fade while the launch image is still decoding.
    await image.timeout(const Duration(seconds: 2), onTimeout: () {});
    return repo;
  }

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
      final prefs = PreferencesScope.of(context)!;
      if (!prefs.welcomed) {
        _brand = false;
        return Opening(
          onEnter: () async {
            await prefs.change('welcomed', true);
            if (!prefs.welcomed && context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('未能保存启动偏好，请重试')));
            }
          },
        );
      }
      if (snapshot.hasData) {
        final timeline = TimelinePage(snapshot.requireData);
        if (!_brand) return timeline;
        return Stack(
          fit: StackFit.expand,
          children: [
            timeline,
            ExcludeSemantics(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 1, end: 0),
                duration: const Duration(milliseconds: 1100),
                curve: const Interval(.57, 1, curve: Curves.easeOut),
                builder: (_, v, child) => v == 0
                    ? const SizedBox.shrink()
                    : Opacity(opacity: v, child: child),
                child: const Opening(),
              ),
            ),
          ],
        );
      }
      if (snapshot.hasError &&
          snapshot.connectionState == ConnectionState.done) {
        return LibraryRecovery(
          onRetry: () => setState(() => _database = _open()),
        );
      }
      return const Opening();
    },
  );
}
