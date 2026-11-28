import 'package:alice_mobile/auth/pair_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the alice:// QR payload', () {
    final link = PairLink.parse(
      'alice://pair?v=1&host=192.168.1.10&port=9119&code=R9QW4MC3TQ&tls=0&name=Studio',
    );

    expect(link, isNotNull);
    expect(link!.host, '192.168.1.10');
    expect(link.port, 9119);
    expect(link.code, 'R9QW4MC3TQ');
    expect(link.tls, isFalse);
    expect(link.name, 'Studio');
  });

  test('accepts an https pairing link', () {
    final link = PairLink.parse(
      'https://alice.example.com/pair?code=ABC1234567&host=alice.example.com&port=443',
    );

    expect(link, isNotNull);
    expect(link!.tls, isTrue);
    expect(link.port, 443);
  });

  test('tls=1 marks the link secure', () {
    final link = PairLink.parse('alice://pair?host=h&port=1&code=C&tls=1');
    expect(link!.tls, isTrue);
  });

  test('rejects links without a code or host', () {
    expect(PairLink.parse('alice://pair?host=h&port=1'), isNull);
    expect(PairLink.parse('alice://pair?code=C&port=1'), isNull);
    expect(PairLink.parse('https://example.com'), isNull);
    expect(PairLink.parse('not a link'), isNull);
    expect(PairLink.parse(''), isNull);
  });
}
