import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../net/connection.dart';
import '../../protocol/models.dart';
import '../../storage/session_cache.dart';

/// Sessions list: cache first (instant, offline), then the network.
class SessionsNotifier extends StateNotifier<AsyncValue<List<SessionRow>>> {
  SessionsNotifier(this._ref) : super(const AsyncValue.loading()) {
    refresh();
  }

  final Ref _ref;

  Future<void> refresh({String? query}) async {
    final client = _ref.read(aliceClientProvider);
    final cache = _ref.read(sessionCacheProvider);
    final serverId = client?.server.id;

    if (serverId != null) {
      final cached = await cache.loadSessions(serverId);
      if (cached.isNotEmpty && mounted) {
        state = AsyncValue.data(cached);
      }
    }

    if (client == null) {
      if (mounted && state is! AsyncData) {
        state = const AsyncValue.data([]);
      }
      return;
    }

    try {
      final rows = await client.listSessions(limit: 100, query: query);
      if (serverId != null) {
        await cache.saveSessions(serverId, rows);
      }
      if (mounted) {
        state = AsyncValue.data(rows);
      }
    } catch (error, stack) {
      if (mounted && state is! AsyncData) {
        state = AsyncValue.error(error, stack);
      }
    }
  }
}

final sessionsProvider =
    StateNotifierProvider<SessionsNotifier, AsyncValue<List<SessionRow>>>(
  (ref) => SessionsNotifier(ref),
);
