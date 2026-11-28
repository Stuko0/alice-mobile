import 'package:alice_mobile/features/chat/chat_controller.dart';
import 'package:alice_mobile/features/chat/pending_store.dart';
import 'package:alice_mobile/net/connection.dart';
import 'package:alice_mobile/net/server_config.dart';
import 'package:alice_mobile/protocol/alice_client.dart';
import 'package:alice_mobile/protocol/json_rpc.dart';
import 'package:alice_mobile/storage/session_cache.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_gateway.dart';

void main() {
  late FakeGatewayTransport transport;
  late AliceClient client;
  late ProviderContainer container;
  late ProviderSubscription<ChatState> subscription;

  const args = ChatArgs('stored1');

  ChatState read() => container.read(chatControllerProvider(args));
  ChatController ctrl() =>
      container.read(chatControllerProvider(args).notifier);

  void gateway(
      Map<String, dynamic> Function(String method, Map<String, dynamic> params)
          handler) {
    transport.onRequest = handler;
  }

  void boot(AliceClient aliceClient, ChatArgs chatArgs) {
    container = ProviderContainer(
      overrides: [
        aliceClientProvider.overrideWithValue(aliceClient),
        sessionCacheProvider.overrideWithValue(MemorySessionCache()),
      ],
    );
    subscription =
        container.listen(chatControllerProvider(chatArgs), (_, __) {});
  }

  Map<String, dynamic> defaultHandler(
      String method, Map<String, dynamic> params) {
    switch (method) {
      case 'session.resume':
        return {
          'session_id': 'live1',
          'resumed': 'stored1',
          'info': {
            'title': 'Hello session',
            'model': 'test/model',
            'usage': {
              'context_used': 10,
              'context_max': 100,
              'context_percent': 10
            },
          },
        };
      case 'session.history':
        return {
          'messages': [
            {'seq': 0, 'role': 'user', 'text': 'hi'},
            {'seq': 1, 'role': 'assistant', 'text': 'hello'},
          ],
          'total': 2,
          'has_older': false,
        };
      default:
        return {'ok': true};
    }
  }

  setUp(() {
    transport = FakeGatewayTransport();
    transport.onRequest = defaultHandler;
    client = AliceClient(
      rpc: JsonRpcClient(transport),
      server: const ServerConfig(
          id: 'srv', name: 'Studio', host: 'h', port: 1, token: 't'),
    );
    boot(client, args);
  });

  tearDown(() async {
    subscription.close();
    container.dispose();
    await transport.close();
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 80));

  test('resumes the session and renders history', () async {
    await settle();
    final state = read();

    expect(state.loading, isFalse);
    expect(state.handle?.liveId, 'live1');
    expect(state.title, 'Hello session');
    expect(state.entries.map((e) => e.text), ['hi', 'hello']);
    expect(state.contextPercent, 10);
    expect(transport.lastRequest('session.resume')!['params'], {
      'session_id': 'stored1',
      'include_messages': false,
    });
  });

  test('coalesces deltas and finalizes the turn', () async {
    await settle();
    transport.emit('message.delta', 'live1', {'text': 'Hel'});
    transport.emit('message.delta', 'live1', {'text': 'lo'});
    await settle();
    expect(read().streamingText, 'Hello');
    expect(read().running, isTrue);

    transport.emit('message.complete', 'live1', {
      'text': 'Hello there',
      'status': 'complete',
      'usage': {'context_used': 20, 'context_max': 100, 'context_percent': 20},
    });
    await settle();

    expect(read().streamingText, '');
    expect(read().running, isFalse);
    expect(read().entries.last.text, 'Hello there');
    expect(read().contextPercent, 20);
  });

  test('events from other sessions are ignored', () async {
    await settle();
    transport.emit('message.delta', 'other', {'text': 'nope'});
    await settle();
    expect(read().streamingText, '');
  });

  test('tool lifecycle updates the card', () async {
    await settle();
    transport.emit('tool.start', 'live1', {
      'tool_id': 't1',
      'name': 'terminal',
      'context': 'npm test',
    });
    await settle();
    expect(read().entries.last.tool?.status, 'running');

    transport.emit('tool.complete', 'live1', {
      'tool_id': 't1',
      'name': 'terminal',
      'summary': '12 tests passed',
      'duration_s': 1.2,
      'inline_diff': '+ ok',
    });
    await settle();

    final tool = read().entries.last.tool!;
    expect(tool.status, 'done');
    expect(tool.summary, '12 tests passed');
    expect(tool.durationS, closeTo(1.2, 0.01));
  });

  test('approval requests surface and respond', () async {
    await settle();
    transport.emit('approval.request', 'live1', {
      'command': 'rm -rf build',
      'description': 'Destructive command',
      'pattern_keys': ['rm'],
    });
    await settle();

    expect(read().approval?.command, 'rm -rf build');
    expect(container.read(pendingRequestsProvider)['live1'], 'rm -rf build');

    await ctrl().approve('once');
    await settle();

    expect(read().approval, isNull);
    expect(container.read(pendingRequestsProvider), isEmpty);
    expect(transport.lastRequest('approval.respond')!['params'], {
      'session_id': 'live1',
      'choice': 'once',
      'all': false,
    });
  });

  test('clarify questions use their request id', () async {
    await settle();
    transport.emit('clarify.request', 'live1', {
      'request_id': 'r1',
      'question': 'Which branch?',
      'choices': ['main', 'dev'],
    });
    await settle();

    expect(read().prompt?.kind, 'clarify');
    await ctrl().answerPrompt('dev');
    await settle();

    expect(read().prompt, isNull);
    expect(transport.lastRequest('clarify.respond')!['params'], {
      'session_id': 'live1',
      'request_id': 'r1',
      'answer': 'dev',
    });
  });

  test('send adds an optimistic message and submits the prompt', () async {
    await settle();
    await ctrl().send('fix the bug');
    await settle();

    expect(read().entries.last.text, 'fix the bug');
    expect(transport.lastRequest('prompt.submit')!['params'], {
      'session_id': 'live1',
      'text': 'fix the bug',
    });
  });

  test('new sessions are created with a cwd', () async {
    subscription.close();
    container.dispose();
    await transport.close();

    transport = FakeGatewayTransport();
    gateway((method, params) {
      if (method == 'session.create') {
        return {
          'session_id': 'live2',
          'stored_session_id': 'stored2',
          'info': {}
        };
      }
      if (method == 'session.history') {
        return {'messages': [], 'total': 0, 'has_older': false};
      }
      return {'ok': true};
    });
    client = AliceClient(
      rpc: JsonRpcClient(transport),
      server: const ServerConfig(
          id: 'srv', name: 'S', host: 'h', port: 1, token: 't'),
    );
    const newArgs = ChatArgs('new', cwd: '/repo');
    boot(client, newArgs);
    await settle();

    expect(transport.lastRequest('session.create')!['params'], {
      'source': 'mobile',
      'cwd': '/repo',
    });
    expect(container.read(chatControllerProvider(newArgs)).handle?.liveId,
        'live2');
  });
}
