import 'dart:async';
import 'dart:convert';

import 'package:alice_mobile/protocol/json_rpc.dart';

/// In-memory JSON-RPC peer: records requests, answers via [onRequest], and can
/// push server events. No sockets, so tests are deterministic.
class FakeGatewayTransport implements RpcTransport {
  final StreamController<String> _inbound =
      StreamController<String>.broadcast();
  final List<Map<String, dynamic>> requests = [];
  Map<String, dynamic> Function(String method, Map<String, dynamic> params)?
      onRequest;

  @override
  Stream<String> get inbound => _inbound.stream;

  @override
  void send(String frame) {
    final decoded = jsonDecode(frame);
    if (decoded is! Map) {
      return;
    }
    final request = decoded.cast<String, dynamic>();
    requests.add(request);
    final method = (request['method'] ?? '').toString();
    final params = (request['params'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    Map<String, dynamic>? result;
    try {
      result = onRequest?.call(method, params);
    } on RpcException catch (error) {
      scheduleMicrotask(() {
        _inbound.add(jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'error': {'code': error.code, 'message': error.message},
        }));
      });
      return;
    }
    if (result != null) {
      scheduleMicrotask(() {
        if (_inbound.isClosed) {
          return;
        }
        _inbound.add(jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'result': result,
        }));
      });
    }
  }

  void emit(String type, String sessionId, Map<String, dynamic> payload) {
    _inbound.add(jsonEncode({
      'jsonrpc': '2.0',
      'method': 'event',
      'params': {'type': type, 'session_id': sessionId, 'payload': payload},
    }));
  }

  Map<String, dynamic>? lastRequest(String method) {
    for (final request in requests.reversed) {
      if (request['method'] == method) {
        return request;
      }
    }
    return null;
  }

  @override
  Future<void> close() async {
    if (!_inbound.isClosed) {
      await _inbound.close();
    }
  }
}
