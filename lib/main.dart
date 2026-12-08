import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/jar_repository.dart';
import 'data/jar_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the phone will not give the app its own storage, the jar still opens
  // and still adds up — it just cannot be kept. The store reports that and the
  // home screen says so, rather than the app refusing to start.
  JarRepository repository;
  try {
    repository = JarRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = JarRepository.unavailable();
  }

  runApp(TaxJarApp(store: JarStore(repository)));
}

class TaxJarApp extends StatefulWidget {
  const TaxJarApp({required this.store, super.key});

  final JarStore store;

  @override
  State<TaxJarApp> createState() => _TaxJarAppState();
}

class _TaxJarAppState extends State<TaxJarApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return JarScope(
      notifier: widget.store,
      child: MaterialApp(
        title: 'Tax Jar',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}
