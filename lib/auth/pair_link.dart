/// The `alice://pair?…` link printed by `alice pair`.
class PairLink {
  const PairLink({
    required this.host,
    required this.port,
    required this.code,
    this.tls = false,
    this.name = '',
    this.profile = '',
  });

  final String host;
  final int port;
  final String code;
  final bool tls;
  final String name;
  final String profile;

  /// Accepts the QR payload (`alice://pair?…`) and a pasted HTTPS link that
  /// carries the same query, so a user can copy/paste instead of scanning.
  static PairLink? parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(text);
    if (uri == null) {
      return null;
    }
    final isAlice =
        uri.scheme == 'alice' && (uri.host == 'pair' || uri.path == '/pair');
    final isHttp = (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.queryParameters.containsKey('code');
    if (!isAlice && !isHttp) {
      return null;
    }
    final params = uri.queryParameters;
    final code = (params['code'] ?? '').trim();
    if (code.isEmpty) {
      return null;
    }
    final host = (params['host'] ?? (isHttp ? uri.host : '')).trim();
    if (host.isEmpty) {
      return null;
    }
    final port = int.tryParse(params['port'] ?? '') ??
        (uri.hasPort ? uri.port : (isHttp ? uri.port : 9119));
    return PairLink(
      host: host,
      port: port > 0 ? port : 9119,
      code: code,
      tls: params['tls'] == '1' ||
          params['tls'] == 'true' ||
          uri.scheme == 'https',
      name: (params['name'] ?? '').trim(),
      profile: (params['profile'] ?? '').trim(),
    );
  }
}
