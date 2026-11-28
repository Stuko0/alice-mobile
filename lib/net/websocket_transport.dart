import 'dart:convert';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../protocol/json_rpc.dart';

/// Real transport: a single WebSocket to `/api/ws?token=…`.
///
/// A 30 s ping keeps NAT mappings warm without polling. Compression is left to
/// the transport defaults: the payloads are small JSON deltas, where
/// permessage-deflate costs CPU per frame without a real byte win.
class WebSocketTransport implements RpcTransport {
  WebSocketTransport(Uri uri, {WebSocketChannel? channel})
      : _channel = channel ??
            IOWebSocketChannel.connect(
              uri,
              pingInterval: const Duration(seconds: 30),
              connectTimeout: const Duration(seconds: 15),
            );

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
