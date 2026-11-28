// Headless end-to-end smoke test: the app's real client against the mock
// gateway. Proves pairing, WebSocket JSON-RPC, session resume/history, a
// streamed turn and the completion event — no emulator needed.
//
//   dart run tool/mock_alice.dart &
//   dart run tool/smoke_mock.dart [host] [port]
import 'dart:async';
import 'dart:io';

import 'package:alice_mobile/auth/pairing_service.dart';
import 'package:alice_mobile/net/server_config.dart';
import 'package:alice_mobile/net/websocket_transport.dart';
import 'package:alice_mobile/protocol/alice_client.dart';
import 'package:alice_mobile/protocol/json_rpc.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> args) async {
  final host = args.isNotEmpty ? args[0] : '127.0.0.1';
  final port = args.length > 1 ? int.parse(args[1]) : 9119;
  final failures = <String>[];

  ServerConfig? config;
  try {
    config = await PairingService(http.Client()).redeem(
      host: host,
      port: port,
      code: 'TEST123456',
      deviceName: 'smoke-test',
    );
    _check(failures, config.token.isNotEmpty, 'pairing returns a device token');
    _check(failures, config.id == 'dev_mock', 'pairing returns the device id');
  } catch (error) {
    _fail(failures, 'pairing: $error');
  }

  if (config == null) {
    _report(failures);
    return;
  }

  final rpc = JsonRpcClient(WebSocketTransport(config.websocketUri));
  final client = AliceClient(rpc: rpc, server: config);
  final events = <String>[];
  final deltas = StringBuffer();
  final done = Completer<void>();
  final sub = client.events.listen((event) {
    events.add(event.type);
    if (event.type == 'message.delta') {
      deltas.write(event.payload['text'] ?? '');
    }
    if (event.type == 'message.complete' && !done.isCompleted) {
      done.complete();
    }
  });

  try {
    final sessions = await client.listSessions();
    _check(failures, sessions.isNotEmpty, 'session.list returns sessions');

    final handle = await client.resume(sessions.first.id);
    _check(failures, handle.liveId.isNotEmpty, 'session.resume returns a live id');

    final page = await client.history(handle.liveId, limit: 10);
    _check(failures, page.messages.isNotEmpty, 'session.history returns messages');

    final projects = await client.projectsTree();
    _check(failures, projects.isNotEmpty, 'projects.tree returns projects');

    final processes = await client.processes(handle.liveId);
    _check(failures, processes.isNotEmpty, 'process.list returns shells');

    await client.prompt(handle.liveId, 'deploy this');
    await done.future.timeout(const Duration(seconds: 20));

    _check(failures, deltas.toString().isNotEmpty, 'message.delta streamed text');
    _check(failures, events.contains('tool.start'), 'tool.start observed');
    _check(failures, events.contains('approval.request'), 'approval.request observed');
    _check(failures, events.contains('message.complete'), 'message.complete observed');

    const choice = 'session';
    await client.approve(handle.liveId, choice);
    _check(failures, true, 'approval.respond accepted');
  } catch (error) {
    _fail(failures, 'turn: $error');
  } finally {
    await sub.cancel();
    await rpc.close();
  }

  _report(failures);
}

void _check(List<String> failures, bool condition, String label) {
  stdout.writeln('${condition ? 'OK  ' : 'FAIL'}  $label');
  if (!condition) {
    failures.add(label);
  }
}

void _fail(List<String> failures, String message) {
  stdout.writeln('FAIL  $message');
  failures.add(message);
}

void _report(List<String> failures) {
  stdout.writeln('');
  if (failures.isEmpty) {
    stdout.writeln('smoke: all checks passed');
    exit(0);
  }
  stdout.writeln('smoke: ${failures.length} check(s) failed');
  exit(1);
}
