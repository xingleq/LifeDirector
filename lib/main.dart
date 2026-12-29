import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/journal.dart';
import 'timeline/timeline_page.dart';

void main() => runApp(const LifeDirectorApp());

class LifeDirectorApp extends StatelessWidget {
  const LifeDirectorApp({super.key, this.repository});
  final EntryRepository? repository;

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFF141615);
    const gold = Color(0xFFF1C387);
    return MaterialApp(
      title: 'Life Director',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: gold,
          brightness: Brightness.dark,
          primary: gold,
          surface: background,
        ),
        scaffoldBackgroundColor: background,
        appBarTheme: const AppBarTheme(
          backgroundColor: background,
          scrolledUnderElevation: 0,
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: gold,
          foregroundColor: Color(0xFF302312),
          shape: StadiumBorder(),
        ),
      ),
      home: repository == null
          ? const _OpenJournal()
          : TimelinePage(repository!),
    );
  }
}

class _OpenJournal extends StatefulWidget {
  const _OpenJournal();

  @override
  State<_OpenJournal> createState() => _OpenJournalState();
}

class _OpenJournalState extends State<_OpenJournal> {
  late Future<JournalDatabase> _database = JournalDatabase.open();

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
        return TimelinePage(EntryRepository(snapshot.requireData));
      }
      return Scaffold(
        body: Center(
          child: snapshot.hasError
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('无法打开本地记录，请检查设备存储空间'),
                    TextButton(
                      onPressed: () =>
                          setState(() => _database = JournalDatabase.open()),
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
