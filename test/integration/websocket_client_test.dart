import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alice_mobile/net/server_config.dart';
import 'package:alice_mobile/net/websocket_transport.dart';
import 'package:alice_mobile/protocol/alice_client.dart';
import 'package:alice_mobile/protocol/json_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late StreamSubscription<HttpRequest> listener;
  final events = <String>[];

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    listener = server.listen((request) async {
      if (request.uri.path != '/api/ws') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({
        'jsonrpc': '2.0',
        'method': 'event',
        'params': {'type': 'gateway.ready', 'session_id': '', 'payload': {}},
      }));
      socket.listen((frame) {
        final request = jsonDecode(frame as String) as Map<String, dynamic>;
        final method = request['method'];
        if (method == 'session.list') {
          socket.add(jsonEncode({
            'jsonrpc': '2.0',
            'id': request['id'],
            'result': {
              'sessions': [
                {
                  'id': 's1',
                  'title': 'One',
                  'source': 'mobile',
                  'message_count': 2
                },
              ],
            },
          }));
        } else if (method == 'prompt.submit') {
          socket.add(jsonEncode({
            'jsonrpc': '2.0',
            'id': request['id'],
            'result': {'status': 'ok'},
          }));
          events.add('prompt');
          socket.add(jsonEncode({
            'jsonrpc': '2.0',
            'method': 'event',
            'params': {
              'type': 'message.delta',
              'session_id': 'live1',
              'payload': {'text': 'streamed'},
            },
          }));
        }
      });
    });
  });

  tearDown(() async {
    await listener.cancel();
    await server.close(force: true);
    events.clear();
  });

  test('talks JSON-RPC over a real WebSocket', () async {
    final config = ServerConfig(
      id: 'srv',
      name: 'Local',
      host: '127.0.0.1',
      port: server.port,
      token: 'token',
    );
    final transport = WebSocketTransport(config.websocketUri);
    final rpc = JsonRpcClient(transport);
    final client = AliceClient(rpc: rpc, server: config);

    final received = <String>[];
    final sub = client.events.listen((event) => received.add(event.type));

    final sessions = await client.listSessions();
    expect(sessions.single.title, 'One');
    expect(sessions.single.id, 's1');

    await client.prompt('live1', 'hi');
    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(events, contains('prompt'));
    expect(received, contains('message.delta'));

    await sub.cancel();
    await rpc.close();
  });
}
