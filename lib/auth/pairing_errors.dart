/// Turn a transport failure into something a person can act on.
///
/// Pairing is the first thing the app ever does against a self-hosted server,
/// so the raw `SocketException` text is where most setups get stuck: "No route
/// to host" and "Connection refused" mean different fixes, and both look like
/// a bug when printed verbatim.
String pairingFailureMessage({
  required String host,
  required int port,
  required Object error,
}) {
  final text = error.toString();
  final target = '$host:$port';

  if (text.contains('No route to host') || text.contains('errno = 113')) {
    return 'No route to $target. Check that the phone and the computer are on '
        'the same Wi-Fi, and that Alice listens on all interfaces: '
        'alice serve --host 0.0.0.0';
  }

  if (text.contains('Connection refused') || text.contains('errno = 111')) {
    return '$target refused the connection. Alice is probably bound to '
        '127.0.0.1 — start one with: alice serve --host 0.0.0.0';
  }

  if (text.contains('TimeoutException') ||
      text.contains('Connection timed out') ||
      text.contains('errno = 110')) {
    return 'Timed out reaching $target. Check the IP and port, that the phone '
        'is on the same network, and that the computer firewall allows it.';
  }

  if (text.contains('HandshakeException') ||
      text.contains('CERTIFICATE') ||
      text.contains('TlsException')) {
    return 'The TLS handshake with $target failed. Only turn on “Use HTTPS / '
        'WSS” when Alice is behind a TLS tunnel.';
  }

  if (text.contains('errno = 101') || text.contains('Network is unreachable')) {
    return 'The phone has no route to $target. Connect it to Wi-Fi (or the '
        'same network as the computer) and try again.';
  }

  return 'Could not reach $target — $error';
}
