import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'design/theme.dart';
import 'router.dart';

class AliceMobileApp extends ConsumerStatefulWidget {
  const AliceMobileApp({super.key});

  @override
  ConsumerState<AliceMobileApp> createState() => _AliceMobileAppState();
}

class _AliceMobileAppState extends ConsumerState<AliceMobileApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(appVisibilityProvider.notifier).set(
          state == AppLifecycleState.resumed,
        );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Alice Mobile',
      debugShowCheckedModeBanner: false,
      theme: aliceDark,
      darkTheme: aliceDark,
      themeMode: ThemeMode.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// True while the app is in the foreground (used to decide whether an
/// approval needs a system notification).
class AppVisibility extends StateNotifier<bool> {
  AppVisibility() : super(true);

  void set(bool visible) => state = visible;
}

final appVisibilityProvider = StateNotifierProvider<AppVisibility, bool>(
  (ref) => AppVisibility(),
);
