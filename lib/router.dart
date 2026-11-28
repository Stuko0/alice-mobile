import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/chat/chat_screen.dart';
import 'features/connections/connections_screen.dart';
import 'features/home/home_screen.dart';
import 'features/pairing/pair_screen.dart';
import 'features/projects/projects_screen.dart';
import 'features/settings/settings_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
      GoRoute(
          path: '/servers',
          builder: (context, state) => const ConnectionsScreen()),
      GoRoute(path: '/pair', builder: (context, state) => const PairScreen()),
      GoRoute(
          path: '/projects',
          builder: (context, state) => const ProjectsScreen()),
      GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen()),
      GoRoute(
        path: '/chat/:sessionId',
        builder: (context, state) => ChatScreen(
          storedId: state.pathParameters['sessionId']!,
          cwd: state.uri.queryParameters['cwd'],
          initialTitle: state.uri.queryParameters['title'],
        ),
      ),
    ],
  );
});
