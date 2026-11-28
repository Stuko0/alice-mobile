import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../net/server_config.dart';
import 'secure_store.dart';

/// Persists paired servers (tokens included) in the platform keystore.
class ServerStore {
  ServerStore(this._store);

  static const _key = 'alice.servers.v1';
  final SecureStore _store;

  Future<List<ServerConfig>> load() async {
    final raw = await _store.read(_key);
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      return decoded
          .whereType<Map>()
          .map((e) => ServerConfig.fromJson(e.cast<String, dynamic>()))
          .where((s) => s.host.isNotEmpty && s.token.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<ServerConfig> servers) => _store.write(
        _key,
        jsonEncode(servers.map((s) => s.toJson()).toList()),
      );
}

class ServersNotifier extends StateNotifier<List<ServerConfig>> {
  ServersNotifier(this._store) : super(const []) {
    _load();
  }

  final ServerStore _store;

  Future<void> _load() async {
    final servers = await _store.load();
    if (mounted) {
      state = servers;
    }
  }

  Future<void> upsert(ServerConfig server) async {
    final next = [...state.where((s) => s.id != server.id), server];
    state = next;
    await _store.save(next);
  }

  Future<void> remove(String id) async {
    final next = state.where((s) => s.id != id).toList();
    state = next;
    await _store.save(next);
  }

  Future<void> updateToken(String id, String token) async {
    final next = [
      for (final s in state) s.id == id ? s.copyWith(token: token) : s
    ];
    state = next;
    await _store.save(next);
  }
}

final secureStoreProvider =
    Provider<SecureStore>((ref) => FlutterSecureStore());

final serverStoreProvider = Provider<ServerStore>(
  (ref) => ServerStore(ref.read(secureStoreProvider)),
);

final serversProvider =
    StateNotifierProvider<ServersNotifier, List<ServerConfig>>(
        (ref) => ServersNotifier(ref.read(serverStoreProvider)));

/// Id of the server the UI is currently pointed at (persisted implicitly by
/// the connection; this atom survives navigation within a run).
final activeServerIdProvider = StateProvider<String?>((ref) => null);
