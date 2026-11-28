import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../protocol/json_rpc.dart';

/// Real transport: a single WebSocket to `/api/ws?token=…`.
class WebSocketTransport implements RpcTransport {
  WebSocketTransport(Uri uri, {WebSocketChannel? channel})
      : _channel = channel ?? WebSocketChannel.connect(uri);

  final WebSocketChannel _channel;

  @override
  Stream<String> get inbound => _channel.stream.map(
        (frame) => frame is String ? frame : utf8.decode(frame as List<int>),
      );

  @override
  void send(String frame) => _channel.sink.add(frame);

  @override
  Future<void> close() async {
    try {
      await _channel.sink.close();
    } catch (_) {
      // already closed
    }
  }
}
