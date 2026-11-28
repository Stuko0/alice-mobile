import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../protocol/alice_client.dart';
import '../protocol/json_rpc.dart';
import 'server_config.dart';
import 'websocket_transport.dart';

enum ConnectionStatus { disconnected, connecting, connected, error }

class ConnectionState {
  const ConnectionState({
    this.status = ConnectionStatus.disconnected,
    this.server,
    this.error,
    this.client,
  });

  final ConnectionStatus status;
  final ServerConfig? server;
  final String? error;
  final AliceClient? client;

  bool get isConnected =>
      status == ConnectionStatus.connected && client != null;

  ConnectionState copyWith({
    ConnectionStatus? status,
    ServerConfig? server,
    String? error,
    AliceClient? client,
    bool clearError = false,
    bool clearServer = false,
  }) =>
      ConnectionState(
        status: status ?? this.status,
        server: clearServer ? null : (server ?? this.server),
        error: clearError ? null : (error ?? this.error),
        client: client ?? this.client,
      );
}

typedef TransportFactory = RpcTransport Function(Uri uri);

final transportFactoryProvider = Provider<TransportFactory>(
  (ref) => (uri) => WebSocketTransport(uri),
);

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Owns the single WebSocket for the active server.
///
/// One socket per connection, exponential backoff, and a cheap liveness RPC on
/// connect so a bad token fails loudly instead of looking "connected".
class AliceConnection extends StateNotifier<ConnectionState> {
  AliceConnection(this._ref) : super(const ConnectionState());

  final Ref _ref;
  JsonRpcClient? _rpc;
  StreamSubscription<Map<String, dynamic>>? _eventSub;
  Timer? _retry;
  int _attempt = 0;
  bool _manualClose = false;
  ServerConfig? _server;

  AliceClient? get client => state.client;

  Future<void> connect(ServerConfig server) async {
    _manualClose = false;
    _server = server;
    _attempt = 0;
    await _open(server);
  }

  Future<void> _open(ServerConfig server) async {
    await _teardown();
    state =
        ConnectionState(status: ConnectionStatus.connecting, server: server);
    try {
      final transport =
          _ref.read(transportFactoryProvider)(server.websocketUri);
      final rpc = JsonRpcClient(transport);
      final client = AliceClient(
        rpc: rpc,
        server: server,
        httpClient: _ref.read(httpClientProvider),
      );
      // Validates the device token and that the gateway answers.
      await rpc.call('session.list', {'limit': 1}, const Duration(seconds: 15));
      _rpc = rpc;
      _eventSub = rpc.events.listen(
        (_) {},
        onDone: _onTransportClosed,
        onError: (Object _) => _onTransportClosed(),
      );
      _attempt = 0;
      state = ConnectionState(
        status: ConnectionStatus.connected,
        server: server,
        client: client,
      );
    } catch (error) {
      state = ConnectionState(
        status: ConnectionStatus.error,
        server: server,
        error: _friendly(error),
      );
      _scheduleRetry();
    }
  }

  void _onTransportClosed() {
    if (_manualClose) {
      return;
    }
    _rpc = null;
    _eventSub = null;
    state = ConnectionState(
      status: ConnectionStatus.error,
      server: _server,
      error: 'Connection lost. Reconnecting…',
    );
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_manualClose || _server == null) {
      return;
    }
    _retry?.cancel();
    const delays = [1, 2, 4, 8, 15, 30];
    final seconds = delays[_attempt.clamp(0, delays.length - 1)];
    _attempt += 1;
    _retry = Timer(Duration(seconds: seconds), () {
      final server = _server;
      if (!_manualClose && server != null) {
        unawaited(_open(server));
      }
    });
  }

  Future<void> retryNow() async {
    final server = _server;
    if (server != null) {
      _retry?.cancel();
      _attempt = 0;
      await _open(server);
    }
  }

  Future<void> disconnect() async {
    _manualClose = true;
    _retry?.cancel();
    await _teardown();
    state = const ConnectionState();
  }

  Future<void> _teardown() async {
    await _eventSub?.cancel();
    _eventSub = null;
    final rpc = _rpc;
    _rpc = null;
    if (rpc != null) {
      await rpc.close();
    }
  }

  String _friendly(Object error) {
    if (error is TimeoutException) {
      return 'Server did not answer. Is `alice serve` running?';
    }
    if (error is RpcException) {
      return error.message;
    }
    final text = error.toString();
    if (text.contains('401') || text.contains('403')) {
      return 'Pairing expired or revoked. Pair again.';
    }
    return text.replaceFirst('Exception: ', '');
  }

  @override
  void dispose() {
    _manualClose = true;
    _retry?.cancel();
    _eventSub?.cancel();
    _rpc?.close();
    super.dispose();
  }
}

final connectionProvider =
    StateNotifierProvider<AliceConnection, ConnectionState>(
        (ref) => AliceConnection(ref));

/// Convenience selectors used across the UI.
final aliceClientProvider = Provider<AliceClient?>(
  (ref) => ref.watch(connectionProvider.select((s) => s.client)),
);

final connectionStatusProvider = Provider<ConnectionStatus>(
  (ref) => ref.watch(connectionProvider.select((s) => s.status)),
);
