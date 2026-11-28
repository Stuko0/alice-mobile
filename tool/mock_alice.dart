// A tiny stand-in for `alice serve`, for working on the app without a computer.
//
//   dart run tool/mock_alice.dart            # listens on 0.0.0.0:9119
//
// It implements the pairing endpoint, the JSON-RPC methods the app calls, and a
// scripted turn (streaming text + a tool card + optionally an approval) so the
// whole UI can be exercised from an emulator or a phone on the same network.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _deviceToken = 'mock-device-token';
const _port = int.fromEnvironment('PORT', defaultValue: 9119);

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
  stdout.writeln('Mock Alice listening on http://0.0.0.0:$_port');
  stdout.writeln('Pair with code: TEST123456   (or any code)');
  stdout.writeln('Then run: flutter run');

  await for (final request in server) {
    unawaited(_handle(request));
  }
}

Future<void> _handle(HttpRequest request) async {
  final path = request.uri.path;
  try {
    if (path == '/api/pair' && request.method == 'POST') {
      await utf8.decoder.bind(request).join();
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'ok': true,
        'protocol': 1,
        'device_id': 'dev_mock',
        'device_token': _deviceToken,
        'scopes': ['read', 'prompt', 'approve'],
        'profile': '',
      }));
      await request.response.close();
      return;
    }
    if (path == '/api/pair/me') {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'ok': true,
        'device': {
          'id': 'dev_mock',
          'name': 'Mock phone',
          'scopes': ['read', 'prompt', 'approve']
        },
      }));
      await request.response.close();
      return;
    }
    if (path == '/api/upload' && request.method == 'POST') {
      final bytes = await request.fold<List<int>>([], (a, b) => a..addAll(b));
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'ok': true,
        'path': '/tmp/mock-upload.bin',
        'bytes': bytes.length,
        'name': request.uri.queryParameters['name'] ?? 'upload',
      }));
      await request.response.close();
      return;
    }
    if (path == '/api/ws') {
      final socket = await WebSocketTransformer.upgrade(request);
      _Session(socket);
      return;
    }
    request.response.statusCode = 404;
    await request.response.close();
  } catch (error) {
    request.response.statusCode = 500;
    request.response.write('$error');
    await request.response.close();
  }
}

class _Session {
  _Session(this.socket) {
    _send({
      'jsonrpc': '2.0',
      'method': 'event',
      'params': {'type': 'gateway.ready', 'session_id': '', 'payload': {}}
    });
    socket.listen(_onFrame, onDone: () => socket.close());
  }

  final WebSocket socket;
  var _turns = 0;

  void _send(Map<String, dynamic> frame) {
    if (socket.readyState == WebSocket.open) {
      socket.add(jsonEncode(frame));
    }
  }

  void _event(String type, String sessionId, Map<String, dynamic> payload) {
    _send({
      'jsonrpc': '2.0',
      'method': 'event',
      'params': {'type': type, 'session_id': sessionId, 'payload': payload}
    });
  }

  Future<void> _onFrame(dynamic raw) async {
    final request = jsonDecode(raw as String) as Map<String, dynamic>;
    final id = request['id'];
    final method = request['method'];
    final params = (request['params'] as Map?)?.cast<String, dynamic>() ?? {};
    Map<String, dynamic>? result;
    switch (method) {
      case 'session.list':
        result = {
          'sessions': [
            {
              'id': 'sess_demo',
              'title': 'Center the div',
              'preview': 'The client wants the logo bigger.',
              'source': 'mobile',
              'started_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
              'updated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
              'message_count': 4,
              'cwd': '/home/you/studio',
              'git_branch': 'main',
              'git_repo_root': '/home/you/studio',
            },
            {
              'id': 'sess_demo_2',
              'title': 'Deploy on a Friday',
              'preview': 'Brave. Starting the deploy…',
              'source': 'mobile',
              'started_at': 1700000000,
              'updated_at': 1700000000,
              'message_count': 2,
              'cwd': '/home/you/api',
            },
          ],
        };
      case 'session.resume':
        final stored = params['session_id'] ?? 'sess_demo';
        result = {
          'session_id': 'live_$stored',
          'resumed': stored,
          'message_count': 2,
          'messages': [],
          'info': {
            'title': stored == 'sess_demo_2'
                ? 'Deploy on a Friday'
                : 'Center the div',
            'model': 'mock/model',
            'cwd': '/home/you/studio',
            'usage': {
              'context_used': 1200,
              'context_max': 128000,
              'context_percent': 1
            },
          },
        };
      case 'session.create':
        result = {
          'session_id': 'live_new_${++_turns}',
          'stored_session_id': 'sess_new_$_turns',
          'message_count': 0,
          'messages': [],
          'info': {'title': 'New session', 'cwd': params['cwd'] ?? ''},
        };
      case 'session.history':
        result = {
          'messages': [
            {
              'seq': 0,
              'role': 'user',
              'text': 'I spent three hours centering a div. Please help.'
            },
            {
              'seq': 1,
              'role': 'assistant',
              'text':
                  'Flexbox to the rescue:\n\n```css\n.parent { display: flex; align-items: center; justify-content: center; }\n```\nDignity restored.'
            },
          ],
          'total': 2,
          'has_older': false,
        };
      case 'projects.tree':
        result = {
          'projects': [
            {
              'id': 'studio',
              'label': 'studio',
              'path': '/home/you/studio',
              'sessionCount': 1,
              'lastActive': 0,
              'previewSessions': [
                {
                  'id': 'sess_demo',
                  'title': 'Center the div',
                  'updated_at': 1700000000
                },
              ],
            },
          ],
        };
      case 'process.list':
        result = {
          'processes': [
            {
              'process_id': 'p1',
              'command': './deploy.sh production',
              'status': 'running'
            },
          ],
        };
      case 'prompt.submit':
        result = {'status': 'ok'};
        final text = (params['text'] ?? '').toString().toLowerCase();
        final live = (params['session_id'] ?? 'live').toString();
        unawaited(_scriptedTurn(live, text));
      default:
        result = {'ok': true};
    }
    if (id != null) {
      _send({'jsonrpc': '2.0', 'id': id, 'result': result});
    }
  }

  Future<void> _scriptedTurn(String liveId, String text) async {
    _event('status.update', liveId, {'kind': 'thinking', 'text': 'Thinking…'});
    const reply =
        'Here is what I would change: the header needs `padding: 24px 32px` and the CTA a `border-radius: 8px`.';
    for (var i = 0; i < reply.length; i += 8) {
      await Future<void>.delayed(const Duration(milliseconds: 45));
      _event('message.delta', liveId, {
        'text': reply.substring(i, i + 8 > reply.length ? reply.length : i + 8)
      });
    }
    _event('tool.start', liveId,
        {'tool_id': 't1', 'name': 'read_file', 'context': 'index.html'});
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _event('tool.complete', liveId, {
      'tool_id': 't1',
      'name': 'read_file',
      'summary': 'Read 42 lines',
      'duration_s': 0.4,
    });
    if (text.contains('deploy')) {
      _event('approval.request', liveId, {
        'command': './deploy.sh production',
        'description': 'Destructive command outside the workspace',
        'pattern_keys': ['deploy'],
      });
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    _event('message.complete', liveId, {
      'text': '$reply\n\nDone. Want me to apply it?',
      'status': 'complete',
      'usage': {
        'model': 'mock/model',
        'context_used': 1800,
        'context_max': 128000,
        'context_percent': 1
      },
    });
  }
}
