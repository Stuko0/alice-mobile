import 'dart:async';
import 'dart:convert';

/// A JSON-RPC error returned by Alice.
class RpcException implements Exception {
  RpcException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'RpcException($code): $message';
}

/// The transport went away (socket closed, app backgrounded, server restart).
class RpcClosed implements Exception {
  const RpcClosed([this.reason = 'connection closed']);

  final String reason;

  @override
  String toString() => 'RpcClosed: $reason';
}

/// Minimal transport seam so unit tests can drive the client without a socket.
abstract class RpcTransport {
  Stream<String> get inbound;

  void send(String frame);

  Future<void> close();
}

/// JSON-RPC 2.0 client speaking Alice's `tui_gateway` wire format.
///
/// Requests:  {"jsonrpc":"2.0","id":N,"method":"...","params":{...}}
/// Responses: {"jsonrpc":"2.0","id":N,"result":{...}} | {"error":{code,message}}
/// Events:    {"jsonrpc":"2.0","method":"event","params":{type,session_id,payload}}
class JsonRpcClient {
  JsonRpcClient(this._transport) {
    _subscription = _transport.inbound.listen(
      _handleFrame,
      onError: (Object error, StackTrace stack) =>
          _failAll(RpcClosed('transport error: $error')),
      onDone: () => _failAll(const RpcClosed()),
    );
  }

  final RpcTransport _transport;
  late final StreamSubscription<String> _subscription;
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  int _nextId = 0;
  bool _closed = false;

  /// Server-emitted events (`params` of `method:"event"` frames).
  Stream<Map<String, dynamic>> get events => _events.stream;

  bool get isClosed => _closed;

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic>? params,
    Duration timeout = const Duration(seconds: 60),
  ]) {
    if (_closed) {
      return Future.error(const RpcClosed());
    }
    final id = ++_nextId;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    _transport.send(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params ?? const <String, dynamic>{},
      }),
    );
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('$method timed out', timeout);
      },
    );
  }

  void _handleFrame(String raw) {
    if (raw.trim().isEmpty || _closed) {
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map) {
      return;
    }
    final frame = decoded.cast<String, dynamic>();

    if (frame['method'] == 'event') {
      final params = frame['params'];
      if (params is Map) {
        _events.add(params.cast<String, dynamic>());
      }
      return;
    }

    final id = frame['id'];
    if (id is! int) {
      return;
    }
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) {
      return;
    }
    final error = frame['error'];
    if (error is Map) {
      completer.completeError(
        RpcException(
          (error['code'] as num?)?.toInt() ?? -1,
          (error['message'] ?? 'unknown error').toString(),
        ),
      );
      return;
    }
    final result = frame['result'];
    completer.complete(
      result is Map
          ? result.cast<String, dynamic>()
          : <String, dynamic>{'value': result},
    );
  }

  void _failAll(Object error) {
    if (_closed) {
      return;
    }
    _closed = true;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
    _pending.clear();
    if (!_events.isClosed) {
      _events.close();
    }
  }

  Future<void> close() async {
    _failAll(const RpcClosed('client closed'));
    await _subscription.cancel();
    await _transport.close();
  }
}
