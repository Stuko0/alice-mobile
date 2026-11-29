import 'package:alice_mobile/auth/pairing_errors.dart';
import 'package:flutter_test/flutter_test.dart';

String _message(String error, {String host = '192.168.0.14', int port = 45017}) =>
    pairingFailureMessage(host: host, port: port, error: error);

void main() {
  const target = '192.168.0.14:45017';

  test('no route points at the network and the bind', () {
    final message = _message(
      'ClientException with SocketException: No route to host '
      '(OS Error: No route to host, errno = 113)',
    );

    expect(message, startsWith('No route to $target'));
    expect(message, contains('same Wi-Fi'));
    expect(message, contains('alice serve --host 0.0.0.0'));
  });

  test('connection refused names the loopback bind', () {
    final message = _message(
      'SocketException: Connection refused (OS Error: Connection refused, errno = 111)',
    );

    expect(message, contains('refused the connection'));
    expect(message, contains('127.0.0.1'));
    expect(message, contains('alice serve --host 0.0.0.0'));
  });

  test('timeouts mention the firewall', () {
    final message = _message('TimeoutException after 0:00:20.000000');

    expect(message, startsWith('Timed out reaching $target'));
    expect(message, contains('firewall'));
  });

  test('tls failures point at the HTTPS switch', () {
    final message = _message(
      'HandshakeException: Handshake error in client (OS Error: '
      'CERTIFICATE_VERIFY_FAILED)',
    );

    expect(message, contains('TLS handshake'));
    expect(message, contains('Use HTTPS / WSS'));
  });

  test('anything else keeps the original error', () {
    final message = _message('Weird failure', host: 'alice.local', port: 9119);

    expect(message, 'Could not reach alice.local:9119 — Weird failure');
  });
}
