import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alice_mobile/auth/pairing_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  late HttpServer server;
  late StreamSubscription<HttpRequest> listener;
  final seen = <String, Map<String, dynamic>>{};

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    listener = server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      seen[request.uri.path] = {
        'auth': request.headers.value('authorization') ?? '',
        'body': body,
      };
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/api/pair') {
        request.response.write(jsonEncode({
          'ok': true,
          'protocol': 1,
          'device_id': 'dev_1234',
          'device_token': 'secret-token',
          'scopes': ['read', 'prompt', 'approve'],
        }));
      } else if (request.uri.path == '/api/pair/me') {
        request.response.write(jsonEncode({
          'ok': true,
          'device': {
            'id': 'dev_1234',
            'name': 'Pixel',
            'scopes': ['read']
          },
        }));
      } else if (request.uri.path == '/api/pair/revoke') {
        request.response.write(jsonEncode({'ok': true}));
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await listener.cancel();
    await server.close(force: true);
    seen.clear();
  });

  test('redeem returns a usable ServerConfig', () async {
    final service = PairingService(http.Client());

    final config = await service.redeem(
      host: '127.0.0.1',
      port: server.port,
      code: 'r9qw4mc3tq',
      deviceName: 'Pixel 9',
    );

    expect(config.id, 'dev_1234');
    expect(config.token, 'secret-token');
    expect(config.host, '127.0.0.1');
    expect(config.port, server.port);
    expect(config.websocketUri.queryParameters['token'], 'secret-token');
    final sent = jsonDecode(seen['/api/pair']!['body'] as String);
    expect(sent['code'], 'R9QW4MC3TQ');
    expect(sent['device_name'], 'Pixel 9');
    expect(sent['scopes'], ['read', 'prompt', 'approve']);
  });

  test('bad codes surface the server message', () async {
    server.close(force: true);
    await listener.cancel();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    listener = server.listen((request) async {
      request.response.statusCode = 429;
      request.response.write(
          jsonEncode({'ok': false, 'error': 'too many pairing attempts'}));
      await request.response.close();
    });

    final service = PairingService(http.Client());

    await expectLater(
      service.redeem(
          host: '127.0.0.1', port: server.port, code: 'X', deviceName: 'P'),
      throwsA(isA<PairingException>()
          .having((e) => e.message, 'message', contains('Too many'))),
    );
  });

  test('me and revoke use the device bearer', () async {
    final service = PairingService(http.Client());

    final config = await service.redeem(
      host: '127.0.0.1',
      port: server.port,
      code: 'CODE123456',
      deviceName: 'Pixel',
    );
    final me = await service.me(config);
    expect(me?.name, 'Pixel');
    expect(await service.revoke(config), isTrue);
    expect(seen['/api/pair/me']!['auth'], 'Bearer secret-token');
    expect(seen['/api/pair/revoke']!['auth'], 'Bearer secret-token');
  });
}
